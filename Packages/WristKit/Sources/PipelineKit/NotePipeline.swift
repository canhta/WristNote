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
/// Destination.
public actor NotePipeline: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  private let inbox: ChunkInbox
  private let audioDirectory: URL
  private let engine: any Engine
  private let destinations: [any Destination]
  private var inFlight: Set<UUID> = []
  private let log = Logger(subsystem: "com.canhta.wristnote", category: "pipeline")

  public init(
    modelContainer: ModelContainer,
    inbox: ChunkInbox,
    audioDirectory: URL,
    engine: any Engine,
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

  private func process(_ noteID: UUID) async throws {
    guard !inFlight.contains(noteID), let note = try note(noteID) else { return }
    inFlight.insert(noteID)
    defer { inFlight.remove(noteID) }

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
    note.status = .processing
    try modelContext.save()
    log.info(
      "Processing note \(noteID, privacy: .public), \(recording.durationMilliseconds) ms, partial \(recording.isPartial)"
    )

    let result: EngineResult
    do {
      result = try await engine.makeNote(
        from: EngineInput(
          noteID: noteID,
          audio: recording.audio,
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

    let delivery = Delivery(
      noteID: noteID,
      title: note.title,
      oneLiner: note.oneLiner,
      mode: note.mode,
      items: note.orderedItems.map(\.content)
    )
    var records: [DeliveryRecord] = []
    for destination in destinations {
      let status = await destination.deliver(delivery)
      records.append(
        DeliveryRecord(destination: destination.id.rawValue, succeeded: status == .delivered)
      )
    }
    note.deliveries = records
    try modelContext.save()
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
