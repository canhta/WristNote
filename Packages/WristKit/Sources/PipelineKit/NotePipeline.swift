import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import TransferKit
import os

/// The iPhone pipeline: Chunks of a Recording in, a stored Note out.
///
/// It stores each Chunk, keeps the Note's status current, and once the
/// Recording is complete (or `finish` is called) reassembles the audio, calls
/// the Engine, validates the draft, stores the Note and delivers it to each
/// Destination. While no Engine is set up, a reassembled Recording waits as a
/// queued Note until `processQueuedNotes()`.
public actor NotePipeline: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  private let inbox: ChunkInbox
  private let audioDirectory: URL
  private let engine: @Sendable () throws -> (any Engine)?
  private let destinations: [any Destination]
  private let log = Logger(subsystem: "com.canhta.wristnote", category: "pipeline")

  public init(
    modelContainer: ModelContainer,
    inbox: ChunkInbox,
    audioDirectory: URL,
    engine: @escaping @Sendable () throws -> (any Engine)?,
    destinations: [any Destination]
  ) {
    self.modelContainer = modelContainer
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    self.inbox = inbox
    self.audioDirectory = audioDirectory
    self.engine = engine
    self.destinations = destinations
  }

  /// Takes one Chunk as delivered by the transport, in any order and any
  /// number of times, whether or not the transport already stored it in the
  /// inbox. Processes the Recording once every Chunk up to the final one has
  /// arrived.
  public func receive(_ chunk: Chunk) async throws {
    try inbox.store(chunk)
    try await advance(chunk.metadata.noteID)
  }

  /// Picks up every Recording in the inbox, such as Chunks stored by the
  /// transport just before the app was suspended or quit: each gets its Note,
  /// and complete ones are processed.
  public func resumeStoredRecordings() async throws {
    for noteID in try inbox.noteIDs() {
      try await advance(noteID)
    }
  }

  private func advance(_ noteID: UUID) async throws {
    let note = try note(noteID) ?? insertNote(noteID)
    guard note.status == .syncing else { return }
    if try inbox.progress(noteID: noteID)?.isComplete == true {
      try await process(noteID)
    }
  }

  /// Processes a Recording with whatever Chunks have arrived. Missing Chunks
  /// make the Note partial instead of failing it.
  public func finish(noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .syncing else { return }
    try await process(noteID)
  }

  /// Runs the Engine on every queued Note, such as Recordings that arrived
  /// before the Wearer set up an Engine.
  public func processQueuedNotes() async throws {
    let queued = NoteStatus.queued.rawValue
    let notes = try modelContext.fetch(
      FetchDescriptor<Note>(
        predicate: #Predicate { $0.statusName == queued },
        sortBy: [SortDescriptor(\.createdAt)]
      ))
    for note in notes {
      try await makeNote(note.id)
    }
  }

  /// Reassembles a syncing Recording into a queued Note, then makes the Note.
  /// Reassembly does not suspend, so no other call sees the Note half-done.
  private func process(_ noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .syncing else { return }

    note.status = .queued
    try modelContext.save()

    let audioFileName = "\(noteID.uuidString).m4a"
    let recording: ReassembledRecording
    do {
      try FileManager.default.createDirectory(
        at: audioDirectory, withIntermediateDirectories: true)
      recording = try inbox.reassemble(
        noteID: noteID,
        to: audioDirectory.appending(path: audioFileName)
      )
    } catch {
      // The received Chunks stay in the inbox, so the Recording is not lost.
      note.status = .failed
      try modelContext.save()
      log.error("Reassembly failed for note \(noteID, privacy: .public)")
      throw error
    }
    note.isPartial = recording.isPartial
    note.mode = recording.mode
    note.recording = Recording(
      mode: recording.mode,
      durationMilliseconds: recording.durationMilliseconds,
      audioFileName: audioFileName
    )
    try modelContext.save()
    log.info(
      "Reassembled note \(noteID, privacy: .public), \(recording.durationMilliseconds) ms, partial \(recording.isPartial)"
    )
    try await makeNote(noteID)
  }

  /// Turns a queued Note's reassembled Recording into its content with the
  /// Engine, or leaves it queued while no Engine is set up.
  private func makeNote(_ noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .queued, let recording = note.recording
    else { return }

    guard let engine = try engine() else {
      log.info("Note \(noteID, privacy: .public) queued until an Engine is set up")
      return
    }
    // Set before the first suspension, so a second call finds it taken.
    note.status = .processing
    try modelContext.save()

    let result: EngineResult
    do {
      result = try await engine.makeNote(
        from: EngineInput(
          noteID: noteID,
          audio: audioDirectory.appending(path: recording.audioFileName),
          durationMilliseconds: recording.durationMilliseconds,
          mode: recording.mode,
          recordedAt: note.createdAt,
          timeZone: .current,
          // The Wearer's vocabulary arrives with the profile settings.
          vocabulary: []
        )
      )
    } catch {
      note.status = .failed
      try modelContext.save()
      log.error("Engine failed for note \(noteID, privacy: .public)")
      return
    }

    store(result.draft, in: note)
    note.status = .ready
    try modelContext.save()
    log.info(
      "Note \(noteID, privacy: .public) ready, audio \(result.usage.audioSeconds) s"
    )

    var records: [DeliveryRecord] = []
    for destination in destinations where await destination.isEnabled() {
      if let record = await deliver(Delivery(note), to: destination) { records.append(record) }
    }
    note.deliveries = records
    try modelContext.save()
  }

  /// Delivers a ready Note to one Destination because the Wearer asked, such
  /// as from the Watch, even when its off switch is set. A Note the
  /// Destination already has is not delivered again; a failed delivery is
  /// tried again and its record replaced.
  public func deliver(noteID: UUID, to destinationID: DestinationID) async throws {
    guard let destination = destinations.first(where: { $0.id == destinationID }),
      let note = try note(noteID), note.status == .ready,
      !note.deliveries.contains(where: { $0.destination == destinationID.rawValue && $0.succeeded })
    else { return }
    guard let record = await deliver(Delivery(note), to: destination) else { return }
    note.deliveries =
      note.deliveries.filter { $0.destination != record.destination } + [record]
    try modelContext.save()
  }

  /// The record of delivering what the Destination takes of a Note; nil when
  /// the Note has none of it.
  private func deliver(_ delivery: Delivery, to destination: any Destination) async
    -> DeliveryRecord?
  {
    let delivery = destination.itemKinds.map(delivery.keeping) ?? delivery
    if destination.itemKinds != nil && delivery.items.isEmpty { return nil }
    let status = await destination.deliver(delivery)
    log.info(
      "Note \(delivery.noteID, privacy: .public) to \(destination.id.rawValue, privacy: .public): \(String(describing: status), privacy: .public)"
    )
    return DeliveryRecord(destination: destination.id.rawValue, succeeded: status == .delivered)
  }

  /// Deletes a Note the Wearer discarded, with its Recording audio and its
  /// received Chunks, so a relaunch does not bring it back.
  public func delete(noteID: UUID) throws {
    if let note = try note(noteID) {
      if let fileName = note.recording?.audioFileName {
        let audio = audioDirectory.appending(path: fileName)
        if FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)) {
          try FileManager.default.removeItem(at: audio)
        }
      }
      modelContext.delete(note)
      try modelContext.save()
    }
    try inbox.remove(noteID: noteID)
    log.info("Deleted note \(noteID, privacy: .public)")
  }

  private func store(_ draft: NoteDraft, in note: Note) {
    note.title = draft.title
    note.oneLiner = draft.oneLiner
    note.segments = draft.segments
    note.items = draft.validatedItems.enumerated().map {
      Item(position: $0.offset, content: $0.element)
    }
  }

  private func note(_ noteID: UUID) throws -> Note? {
    try modelContext.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })).first
  }

  private func insertNote(_ noteID: UUID) throws -> Note {
    let note = Note(id: noteID)
    modelContext.insert(note)
    try modelContext.save()
    return note
  }
}
