import CryptoKit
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
/// times back to the Recording), stores the Note, sends it to the Watch and
/// delivers it to each Destination. While no Engine is set up, a reassembled Recording waits as a
/// queued Note until `processQueuedNotes()`. A Recording that stops arriving
/// before it is complete is finished as a partial Note after a `SyncTimeout`,
/// and made again if the rest turns up; the rest becomes a Note of its own
/// when the first one's audio is deleted by then. When the Engine fails for lack of
/// a network, the Note stays queued and is tried again on a `BackoffSchedule`;
/// when it fails for good, the Note is failed until the Wearer calls `retry`.
///
/// This file takes Chunks in; the rest lives beside it by concern:
/// `NotePipeline+Making` (Engine run), `+Retry` (queued and failed Notes),
/// `+Delivery`, `+Templates` (resolving and re-writing), `+Retention`,
/// `+Correction`, `+Deletion` and `+Suspending` (waiting on an Engine or a
/// Destination while the Note may change).
public actor NotePipeline: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  let inbox: ChunkInbox
  let audioDirectory: URL
  let engine: @Sendable () throws(EngineSelection.Block) -> any Engine
  /// Tells the voices in a Recording apart; without one no Segment has a speaker.
  let speakers: (any SpeakerFinder)?
  let destinations: [any Destination]
  let backoff: BackoffSchedule
  let syncTimeout: SyncTimeout
  let retention: @Sendable () -> AudioRetention
  let profile: @Sendable () -> Profile
  let rules: @Sendable () -> [Rule]
  let templates: @Sendable () -> TemplateSettings
  /// The language of the app's interface, for built-in Templates when the
  /// Wearer's Note language is Automatic.
  let interfaceLanguage: @Sendable () -> TemplateLanguage
  let watch: (any WatchDelivery)?
  /// Tells the Wearer about a Note when they may not be in the app.
  let notifier: (any NoteNotifier)?
  /// Whether notifications show the Note's title and text (the Wearer's
  /// privacy switch).
  let showsNoteText: @Sendable () -> Bool
  let now: @Sendable () -> Date
  let timeZone: @Sendable () -> TimeZone
  let calendar: @Sendable () -> (any CalendarSource)?
  let audioRemoved: @Sendable (UUID) -> Void
  /// Told when a Note is deleted or its audio retention ends, so whatever an
  /// Engine keeps for it outside the pipeline (such as request bodies and
  /// replies kept for a rerun) goes too. The pipeline does not know what that
  /// is (ADR-0004).
  let noteDataRemoved: @Sendable (UUID) throws -> Void
  /// Told each Note the Wearer deletes, on either device.
  let noteDeleted: @Sendable (UUID) -> Void
  /// The deliveries under way, each with the calls waiting for it to end.
  var deliveriesUnderWay: [DeliveryClaim: [CheckedContinuation<Void, Never>]] = [:]
  /// The Notes the Engine is working on in this run of the app.
  var beingMade: Set<UUID> = []
  /// The ready Notes this run of the app is delivering.
  var beingDelivered: Set<UUID> = []
  /// What the Watch was last told of each blocked Note, and the block then.
  var blockedReports: [UUID: BlockedReport] = [:]
  let segmenter = Segmenter()
  let log = Logger(category: "pipeline")

  public init(
    modelContainer: ModelContainer,
    inbox: ChunkInbox,
    audioDirectory: URL,
    engine: @escaping @Sendable () throws(EngineSelection.Block) -> any Engine,
    speakers: (any SpeakerFinder)? = nil,
    destinations: [any Destination],
    backoff: BackoffSchedule = .standard,
    syncTimeout: SyncTimeout = .standard,
    retention: @escaping @Sendable () -> AudioRetention = { .default },
    profile: @escaping @Sendable () -> Profile = { Profile() },
    rules: @escaping @Sendable () -> [Rule] = { [] },
    templates: @escaping @Sendable () -> TemplateSettings = { TemplateSettings() },
    interfaceLanguage: @escaping @Sendable () -> TemplateLanguage = {
      TemplateLanguage(locale: .current)
    },
    now: @escaping @Sendable () -> Date = { .now },
    timeZone: @escaping @Sendable () -> TimeZone = { .current },
    calendar: @escaping @Sendable () -> (any CalendarSource)? = { nil },
    audioRemoved: @escaping @Sendable (UUID) -> Void = { _ in },
    watch: (any WatchDelivery)? = nil,
    notifier: (any NoteNotifier)? = nil,
    showsNoteText: @escaping @Sendable () -> Bool = { true },
    noteDataRemoved: @escaping @Sendable (UUID) throws -> Void = { _ in },
    noteDeleted: @escaping @Sendable (UUID) -> Void = { _ in }
  ) {
    self.modelContainer = modelContainer
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    self.inbox = inbox
    self.audioDirectory = audioDirectory
    self.engine = engine
    self.speakers = speakers
    self.destinations = destinations
    self.backoff = backoff
    self.syncTimeout = syncTimeout
    self.retention = retention
    self.profile = profile
    self.rules = rules
    self.templates = templates
    self.interfaceLanguage = interfaceLanguage
    self.now = now
    self.timeZone = timeZone
    self.calendar = calendar
    self.audioRemoved = audioRemoved
    self.watch = watch
    self.notifier = notifier
    self.showsNoteText = showsNoteText
    self.noteDataRemoved = noteDataRemoved
    self.noteDeleted = noteDeleted
  }

  /// Takes one Chunk as delivered by the transport, in any order and any
  /// number of times, whether or not the transport already stored it in the
  /// inbox. Processes the Recording once every Chunk up to the final one has
  /// arrived, then finishes any other Recording that has stalled. `kept` is
  /// called once the Chunk is stored and its Note is in the list, before the
  /// Engine is asked for anything.
  public func receive(_ chunk: Chunk, kept: @Sendable () -> Void = {}) async throws {
    // A deleted Note's Chunk needs no room: `advance` drops it.
    if try !wasDeleted(chunk.metadata.recording.noteID) { try inbox.store(chunk) }
    if let note = try note(chunk.metadata.recording.noteID) {
      note.lastChunkAt = now()
      try modelContext.save()
    }
    try await advance(chunk.metadata.recording.noteID, kept: kept)
    try await finishStalledRecordings()
  }

  /// Picks up every Recording in the inbox, such as Chunks stored by the
  /// transport just before the app was suspended or quit: each gets its Note,
  /// and complete ones are processed. Call it once at launch: a Note still
  /// processing then lost its Engine call when the app quit, so it is queued
  /// again, unless it is being made since the launch, and a ready Note whose
  /// delivery the app was killed in is delivered. A Recording that fails, such
  /// as one whose files cannot be read, holds up no other and is kept.
  public func resumeStoredRecordings() async throws {
    let processing = NoteStatus.processing.rawValue
    for note in try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == processing }))
    where !beingMade.contains(note.id) {
      note.status = .queued
    }
    try modelContext.save()
    await forEach(try inbox.noteIDs(), "Resuming") { try await advance($0) }
    try await resumeDeliveries()
  }

  /// Runs `work` for each Note in turn. One that fails is logged, by its ID
  /// only, and the rest go on.
  func forEach(_ noteIDs: [UUID], _ what: String, _ work: (UUID) async throws -> Void) async {
    for noteID in noteIDs {
      do {
        try await work(noteID)
      } catch {
        log.error(
          "\(what, privacy: .public) note \(noteID, privacy: .public) failed: \(String(describing: type(of: error)), privacy: .public)"
        )
      }
    }
  }

  func advance(_ noteID: UUID, kept: @Sendable () -> Void = {}) async throws {
    if try wasDeleted(noteID) {
      // A late or resent Chunk of a deleted Note: the transport has receipted
      // it, so the Watch lets it go; here it is dropped.
      try inbox.remove(noteID: noteID)
      log.info("Dropped a Chunk of deleted note \(noteID, privacy: .public)")
      return
    }
    guard let progress = try inbox.progress(noteID: noteID) else { return }
    let note =
      try note(noteID)
      ?? insertNote(
        noteID, recordedAt: progress.startedAt, source: progress.source,
        title: progress.fileName ?? "")
    if let lateID = try separateLateChunks(from: note, progress) {
      try await advance(lateID, kept: kept)
      return
    }
    try reopenIfMoreArrived(note, progress)
    kept()
    guard note.status == .syncing else { return }
    if progress.isComplete {
      try await process(noteID)
    }
  }

  /// Hands the Chunks that arrived after a Note's audio was deleted to a Note
  /// of their own, which waits for more of them like any other. Its ID comes
  /// from this Note's, so however often a Chunk is stored or this is cut
  /// short, it is in that one Note. Returns the ID when there were any.
  private func separateLateChunks(from note: Note, _ progress: ChunkInbox.Progress) throws -> UUID?
  {
    guard let recording = note.recording, !recording.hasAudio else { return nil }
    let late = Set(progress.receivedSequences).subtracting(recording.chunkSequences)
    guard !late.isEmpty else { return nil }
    let lateID = note.id.ofLateChunks
    try inbox.move(late.sorted(), ofNote: note.id, to: lateID)
    if let lateNote = try self.note(lateID) {
      lateNote.lastChunkAt = now()
      try modelContext.save()
    }
    log.notice(
      "\(late.count) Chunks of note \(note.id, privacy: .public) came after its audio was deleted; they are note \(lateID, privacy: .public)"
    )
    return lateID
  }

  /// A partial Note whose Recording has gained Chunks since it was
  /// reassembled, such as a missing Chunk that turned up after the
  /// `SyncTimeout`, goes back to syncing so it is made from everything that
  /// arrived. One the Engine is working on is left until that run ends
  /// (`makeAgainIfMoreArrived`). Returns whether the Note went back.
  @discardableResult
  func reopenIfMoreArrived(_ note: Note, _ progress: ChunkInbox.Progress) throws -> Bool {
    guard [.ready, .failed, .queued].contains(note.status), note.isPartial,
      let recording = note.recording, recording.hasAudio,
      Set(progress.receivedSequences).isStrictSuperset(of: recording.chunkSequences)
    else { return false }
    note.status = .syncing
    try modelContext.save()
    log.info("More of note \(note.id, privacy: .public) arrived; it is made again")
    return true
  }

  /// After an Engine run: makes the Note again when Chunks arrived during it,
  /// and tells the Watch it is not finished. Returns whether they did.
  func makeAgainIfMoreArrived(_ noteID: UUID) async throws -> Bool {
    guard let note = try note(noteID), let progress = try inbox.progress(noteID: noteID),
      try reopenIfMoreArrived(note, progress)
    else { return false }
    report(note)
    try await advance(noteID)
    return true
  }

  /// Finishes, as partial Notes, the Recordings that stopped arriving before
  /// they were complete: a Chunk before the final one never came, or the
  /// final one never did, within the `SyncTimeout` since the newest Chunk was
  /// stored. Called on every Chunk, at launch and while the app runs.
  public func finishStalledRecordings() async throws {
    let syncing = NoteStatus.syncing.rawValue
    let now = now()
    let noteIDs = try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == syncing })
    ).map(\.id)
    await forEach(noteIDs, "Finishing stalled") { noteID in
      // Read again: making the one before took a while.
      guard let note = try note(noteID), note.status == .syncing,
        let progress = try inbox.progress(noteID: noteID),
        syncTimeout.hasStalled(progress, lastChunkAt: note.lastChunkAt ?? now, now: now)
      else { return }
      log.info(
        "Note \(noteID, privacy: .public) stalled with \(progress.receivedSequences.count) chunks, final \(progress.finalSequence != nil); finishing it as partial"
      )
      try await process(noteID)
    }
  }

  /// Reassembles a syncing Recording into a queued Note, then makes the Note,
  /// unless it was waiting out a backoff when more of it arrived.
  /// Reassembly does not suspend, so no other call sees the Note half-done,
  /// and nothing is stored until it is done: a kill leaves the Note syncing,
  /// which the next launch resumes.
  func process(_ noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .syncing else { return }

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
      report(note)
      log.error("Reassembly failed for note \(noteID, privacy: .public)")
      throw error
    }
    log.notice(
      "Reassembled note \(noteID, privacy: .public) from \(recording.sequences.count) Chunks, \(recording.missingSequences.count) missing, \(recording.durationMilliseconds) ms, partial \(recording.isPartial)"
    )
    note.status = .queued
    note.isPartial = recording.isPartial
    note.noticeGiven = recording.noticeGiven
    note.mode = recording.mode
    note.recording = Recording(
      mode: recording.mode,
      durationMilliseconds: recording.durationMilliseconds,
      audioFileName: audioFileName,
      startedAt: recording.startedAt,
      markMilliseconds: recording.marks,
      chunkSequences: recording.sequences,
      isIncomplete: recording.isIncomplete
    )
    try modelContext.save()
    if let retryAt = note.retryAt, retryAt > now() {
      report(note)
      return
    }
    try await makeNote(noteID)
  }

  func note(_ noteID: UUID) throws -> Note? {
    try modelContext.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })).first
  }

  /// A new Note for a Recording whose first Chunk arrived; an imported one is
  /// named by its file (`title`) until it is written.
  func insertNote(_ noteID: UUID, recordedAt: Date, source: RecordingSource, title: String) throws
    -> Note
  {
    let note = Note(id: noteID, recordedAt: recordedAt)
    note.source = source
    note.title = title
    note.lastChunkAt = now()
    modelContext.insert(note)
    try modelContext.save()
    return note
  }
}

extension UUID {
  /// The ID of the Note made of the Chunks that arrived after the audio of
  /// the Note with this ID was deleted: always the same for the same Note.
  var ofLateChunks: UUID {
    var hash = SHA256()
    withUnsafeBytes(of: uuid) { hash.update(bufferPointer: $0) }
    hash.update(data: Data("late Chunks".utf8))
    var bytes = Array(hash.finalize().prefix(16))
    // Version 8 (made from a hash), RFC 9562 variant.
    bytes[6] = bytes[6] & 0x0F | 0x80
    bytes[8] = bytes[8] & 0x3F | 0x80
    return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
  }
}
