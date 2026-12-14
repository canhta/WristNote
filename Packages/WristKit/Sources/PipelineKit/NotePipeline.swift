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
/// Recording is complete (or `finish` is called) reassembles the audio,
/// splits it into Segments, calls the Engine, validates the draft (mapping its
/// times back to the Recording), stores the Note and delivers it to each
/// Destination. While no Engine is set up, a reassembled Recording waits as a
/// queued Note until `processQueuedNotes()`.
public actor NotePipeline: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  private let inbox: ChunkInbox
  private let audioDirectory: URL
  private let engine: @Sendable () throws -> (any Engine)?
  private let destinations: [any Destination]
  private let retention: @Sendable () -> AudioRetention
  private let now: @Sendable () -> Date
  private let timeZone: @Sendable () -> TimeZone
  private let audioRemoved: @Sendable (UUID) -> Void
  private let segmenter = Segmenter()
  private let log = Logger(subsystem: "com.canhta.wristnote", category: "pipeline")

  public init(
    modelContainer: ModelContainer,
    inbox: ChunkInbox,
    audioDirectory: URL,
    engine: @escaping @Sendable () throws -> (any Engine)?,
    destinations: [any Destination],
    retention: @escaping @Sendable () -> AudioRetention = { .default },
    now: @escaping @Sendable () -> Date = { .now },
    timeZone: @escaping @Sendable () -> TimeZone = { .current },
    audioRemoved: @escaping @Sendable (UUID) -> Void = { _ in }
  ) {
    self.modelContainer = modelContainer
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    self.inbox = inbox
    self.audioDirectory = audioDirectory
    self.engine = engine
    self.destinations = destinations
    self.retention = retention
    self.now = now
    self.timeZone = timeZone
    self.audioRemoved = audioRemoved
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
      try StoragePolicy.createProtectedDirectory(at: audioDirectory)
      let audio = audioDirectory.appending(path: audioFileName)
      recording = try inbox.reassemble(noteID: noteID, to: audio)
      try StoragePolicy.protect(audio)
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

    let segmentFolder = FileManager.default.temporaryDirectory
      .appending(path: "Segments", directoryHint: .isDirectory)
      .appending(path: noteID.uuidString, directoryHint: .isDirectory)
    defer { removeSegmentAudio(at: segmentFolder) }
    let input: EngineInput
    let result: EngineResult
    let offsetMap: OffsetMap
    do {
      let segmented = try await segment(
        audioDirectory.appending(path: recording.audioFileName), into: segmentFolder)
      offsetMap = segmented.offsetMap
      log.info(
        "Note \(noteID, privacy: .public): \(segmented.segments.count) segments, \(segmented.segments.map(\.durationMilliseconds).reduce(0, +)) ms of \(recording.durationMilliseconds) ms to the engine"
      )
      input = EngineInput(
        noteID: noteID,
        segments: segmented.segments,
        durationMilliseconds: recording.durationMilliseconds,
        mode: recording.mode,
        recordedAt: note.createdAt,
        timeZone: timeZone(),
        // The Wearer's vocabulary arrives with the profile settings.
        vocabulary: []
      )
      result = try await engine.makeNote(from: input)
    } catch {
      note.status = .failed
      try modelContext.save()
      log.error("Processing failed for note \(noteID, privacy: .public)")
      return
    }

    note.mode = recording.mode.resolved(
      durationMilliseconds: recording.durationMilliseconds,
      classification: result.draft.mode)
    store(result.draft, mappedThrough: offsetMap, timeZone: input.timeZone, in: note)
    note.processedAt = now()
    note.usage = result.usage
    note.status = .ready
    try modelContext.save()
    log.info(
      "Note \(noteID, privacy: .public) ready, audio \(result.usage.audioSeconds) s"
    )

    let items = note.orderedItems.map(\.content)
    let delivery = Delivery(
      noteID: noteID,
      recordedAt: note.createdAt,
      title: note.title,
      oneLiner: note.oneLiner,
      mode: note.mode,
      items: items,
      evidence: evidence(of: items, in: note)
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

    do {
      try enforceRetention()
    } catch {
      log.error("Audio retention failed after note \(noteID, privacy: .public)")
    }
  }

  /// Deletes the audio and received Chunks of every ready Note whose
  /// retention period is over. A Note that is queued, processing or failed
  /// keeps its audio, whatever the choice: it may still be needed.
  public func enforceRetention() throws {
    let policy = retention()
    let now = now()
    let ready = NoteStatus.ready.rawValue
    let notes = try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == ready }))
    for note in notes {
      guard let processedAt = note.processedAt,
        policy.isExpired(processedAt: processedAt, now: now)
      else { continue }
      do {
        let hadAudio = note.recording?.hasAudio == true
        try removeAudio(of: note)
        try inbox.remove(noteID: note.id)
        if hadAudio { audioRemoved(note.id) }
      } catch {
        // The audio stays, and the next sweep tries again.
        log.error("Audio of note \(note.id, privacy: .public) was not deleted")
      }
    }
    try modelContext.save()
  }

  private func removeAudio(of note: Note) throws {
    guard let recording = note.recording, recording.hasAudio else { return }
    let audio = audioDirectory.appending(path: recording.audioFileName)
    if FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: audio)
    }
    recording.audioFileName = ""
    log.info("Deleted audio of note \(note.id, privacy: .public)")
  }

  /// Deletes a Note the Wearer discarded, with its Recording audio and its
  /// received Chunks, so a relaunch does not bring it back.
  public func delete(noteID: UUID) throws {
    if let note = try note(noteID) {
      try removeAudio(of: note)
      modelContext.delete(note)
      try modelContext.save()
    }
    try inbox.remove(noteID: noteID)
    log.info("Deleted note \(noteID, privacy: .public)")
  }

  /// Splits the Recording audio into Segments off the actor: decoding a long
  /// Recording takes a while.
  private func segment(_ audio: URL, into folder: URL) async throws -> SegmentedAudio {
    let segmenter = segmenter
    return try await Task.detached { try segmenter.segment(audio, into: folder) }.value
  }

  /// Segment audio is working material for one Engine run; the Recording
  /// audio it came from stays.
  private func removeSegmentAudio(at folder: URL) {
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      log.error("Could not remove segment audio \(folder.lastPathComponent, privacy: .public)")
    }
  }

  private func store(
    _ draft: NoteDraft,
    mappedThrough offsetMap: OffsetMap,
    timeZone: TimeZone,
    in note: Note
  ) {
    note.title = draft.title
    note.oneLiner = draft.oneLiner
    note.segments = draft.segments(mappedThrough: offsetMap)
    note.items = draft.validatedItems(
      mappedThrough: offsetMap, recordedAt: note.createdAt, timeZone: timeZone
    )
    .enumerated().map { Item(position: $0.offset, content: $0.element) }
  }

  /// Where each Item's Evidence replays from, while the Recording audio exists.
  private func evidence(of items: [ItemContent], in note: Note) -> DeliveredEvidence? {
    guard let recording = note.recording, recording.hasAudio else { return nil }
    var replays: [Int: EvidenceReplay] = [:]
    for (index, item) in items.enumerated() {
      replays[index] = EvidenceReplay(
        evidence: item.evidence, segments: note.segments,
        recordingMilliseconds: recording.durationMilliseconds)
    }
    return DeliveredEvidence(
      audio: audioDirectory.appending(path: recording.audioFileName), replays: replays)
  }

  private func note(_ noteID: UUID) throws -> Note? {
    try modelContext.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })).first
  }

  private func insertNote(_ noteID: UUID) throws -> Note {
    let note = Note(id: noteID, createdAt: now())
    modelContext.insert(note)
    try modelContext.save()
    return note
  }
}
