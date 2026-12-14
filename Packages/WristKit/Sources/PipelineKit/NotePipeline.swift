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
/// and made again if the rest turns up. When the Engine fails for lack of
/// a network, the Note stays queued and is tried again on a `BackoffSchedule`;
/// when it fails for good, the Note is failed until the Wearer calls `retry`.
public actor NotePipeline: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  private let inbox: ChunkInbox
  private let audioDirectory: URL
  private let engine: @Sendable () throws -> (any Engine)?
  private let destinations: [any Destination]
  private let backoff: BackoffSchedule
  private let syncTimeout: SyncTimeout
  private let retention: @Sendable () -> AudioRetention
  private let profile: @Sendable () -> Profile
  private let rules: @Sendable () -> [Rule]
  private let watch: (any WatchDelivery)?
  private let now: @Sendable () -> Date
  private let timeZone: @Sendable () -> TimeZone
  private let calendar: @Sendable () -> (any CalendarSource)?
  private let audioRemoved: @Sendable (UUID) -> Void
  private let segmenter = Segmenter()
  private let log = Logger(category: "pipeline")

  public init(
    modelContainer: ModelContainer,
    inbox: ChunkInbox,
    audioDirectory: URL,
    engine: @escaping @Sendable () throws -> (any Engine)?,
    destinations: [any Destination],
    backoff: BackoffSchedule = .standard,
    syncTimeout: SyncTimeout = .standard,
    retention: @escaping @Sendable () -> AudioRetention = { .default },
    profile: @escaping @Sendable () -> Profile = { Profile() },
    rules: @escaping @Sendable () -> [Rule] = { [] },
    now: @escaping @Sendable () -> Date = { .now },
    timeZone: @escaping @Sendable () -> TimeZone = { .current },
    calendar: @escaping @Sendable () -> (any CalendarSource)? = { nil },
    audioRemoved: @escaping @Sendable (UUID) -> Void = { _ in },
    watch: (any WatchDelivery)? = nil
  ) {
    self.modelContainer = modelContainer
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    self.inbox = inbox
    self.audioDirectory = audioDirectory
    self.engine = engine
    self.destinations = destinations
    self.backoff = backoff
    self.syncTimeout = syncTimeout
    self.retention = retention
    self.profile = profile
    self.rules = rules
    self.now = now
    self.timeZone = timeZone
    self.calendar = calendar
    self.audioRemoved = audioRemoved
    self.watch = watch
  }

  /// Takes one Chunk as delivered by the transport, in any order and any
  /// number of times, whether or not the transport already stored it in the
  /// inbox. Processes the Recording once every Chunk up to the final one has
  /// arrived, then finishes any other Recording that has stalled.
  public func receive(_ chunk: Chunk) async throws {
    try inbox.store(chunk)
    if let note = try note(chunk.metadata.noteID) {
      note.lastChunkAt = now()
      try modelContext.save()
    }
    try await advance(chunk.metadata.noteID)
    try await finishStalledRecordings()
  }

  /// Picks up every Recording in the inbox, such as Chunks stored by the
  /// transport just before the app was suspended or quit: each gets its Note,
  /// and complete ones are processed. Call it once at launch: a Note still
  /// processing then lost its Engine call when the app quit, so it is queued
  /// again.
  public func resumeStoredRecordings() async throws {
    let processing = NoteStatus.processing.rawValue
    for note in try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == processing }))
    {
      note.status = .queued
    }
    try modelContext.save()
    for noteID in try inbox.noteIDs() {
      try await advance(noteID)
    }
  }

  private func advance(_ noteID: UUID) async throws {
    if try wasDeleted(noteID) {
      // A late or resent Chunk of a deleted Note: the transport has receipted
      // it, so the Watch lets it go; here it is dropped.
      try inbox.remove(noteID: noteID)
      log.info("Dropped a Chunk of deleted note \(noteID, privacy: .public)")
      return
    }
    guard let progress = try inbox.progress(noteID: noteID) else { return }
    let note = try note(noteID) ?? insertNote(noteID, recordedAt: progress.startedAt)
    try reopenIfMoreArrived(note, progress)
    guard note.status == .syncing else { return }
    if progress.isComplete {
      try await process(noteID)
    }
  }

  /// A partial Note whose Recording has gained Chunks since it was made,
  /// such as a missing Chunk that turned up after the `SyncTimeout`, goes
  /// back to syncing so it is made again from everything that arrived.
  private func reopenIfMoreArrived(_ note: Note, _ progress: ChunkInbox.Progress) throws {
    guard note.status == .ready || note.status == .failed, note.isPartial,
      let recording = note.recording,
      Set(progress.receivedSequences).isStrictSuperset(of: recording.chunkSequences)
    else { return }
    note.status = .syncing
    try modelContext.save()
    log.info("More of note \(note.id, privacy: .public) arrived; it is made again")
  }

  /// Finishes, as partial Notes, the Recordings that stopped arriving before
  /// they were complete: a Chunk before the final one never came, or the
  /// final one never did, within the `SyncTimeout` since the newest Chunk was
  /// stored. Called on every Chunk, at launch and while the app runs.
  public func finishStalledRecordings() async throws {
    let syncing = NoteStatus.syncing.rawValue
    let now = now()
    for note in try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == syncing }))
    {
      let noteID = note.id
      guard let progress = try inbox.progress(noteID: noteID),
        syncTimeout.hasStalled(progress, lastChunkAt: note.lastChunkAt ?? now, now: now)
      else { continue }
      log.info(
        "Note \(noteID, privacy: .public) stalled with \(progress.receivedSequences.count) chunks, final \(progress.finalSequence != nil); finishing it as partial"
      )
      try await process(noteID)
    }
  }

  /// Runs the Engine on every queued Note that is not waiting out a backoff:
  /// Recordings that arrived before the Wearer set up an Engine, and Notes
  /// whose retry time has come.
  public func processQueuedNotes() async throws {
    let now = now()
    for note in try queuedNotes() where note.retryAt.map({ $0 <= now }) ?? true {
      try await makeNote(note.id)
    }
  }

  /// When the next queued Note is due for another attempt; nil when none is
  /// waiting on a clock.
  public func nextRetryDate() throws -> Date? {
    try queuedNotes().compactMap(\.retryAt).min()
  }

  /// Reprocesses a failed Note from its stored audio, or from its received
  /// Chunks when it failed before the audio was assembled, with a fresh set
  /// of attempts. Does nothing for a Note that is not failed.
  public func retry(noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .failed else { return }
    note.failedAttempts = 0
    note.retryAt = nil
    if let recording = note.recording, recording.hasAudio,
      FileManager.default.fileExists(
        atPath: audioDirectory.appending(path: recording.audioFileName).path(percentEncoded: false))
    {
      note.status = .queued
      try modelContext.save()
      try await makeNote(noteID)
    } else {
      note.status = .syncing
      try modelContext.save()
      try await process(noteID)
    }
  }

  private func queuedNotes() throws -> [Note] {
    let queued = NoteStatus.queued.rawValue
    return try modelContext.fetch(
      FetchDescriptor<Note>(
        predicate: #Predicate { $0.statusName == queued },
        sortBy: [SortDescriptor(\.recordedAt)]
      ))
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
      report(note)
      log.error("Reassembly failed for note \(noteID, privacy: .public)")
      throw error
    }
    note.isPartial = recording.isPartial
    note.noticeGiven = recording.noticeGiven
    note.mode = recording.mode
    note.recording = Recording(
      mode: recording.mode,
      durationMilliseconds: recording.durationMilliseconds,
      audioFileName: audioFileName,
      startedAt: recording.startedAt,
      markMilliseconds: recording.marks,
      chunkSequences: recording.sequences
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
      report(note)
      return
    }
    // Set before the first suspension, so a second call finds it taken.
    note.status = .processing
    note.retryAt = nil
    try modelContext.save()
    report(note)

    let segmentFolder = FileManager.default.temporaryDirectory
      .appending(path: "Segments", directoryHint: .isDirectory)
      .appending(path: noteID.uuidString, directoryHint: .isDirectory)
    defer { removeSegmentAudio(at: segmentFolder) }
    let input: EngineInput
    let result: EngineResult
    let offsetMap: OffsetMap
    let markContexts: [MarkContext]
    let event = await calendarEvent(of: recording)
    do {
      let segmented = try await segment(
        audioDirectory.appending(path: recording.audioFileName), into: segmentFolder)
      offsetMap = segmented.offsetMap
      markContexts = FlaggedMarks.contexts(
        marks: recording.markMilliseconds, segments: segmented.segments,
        mappedThrough: offsetMap)
      log.info(
        "Note \(noteID, privacy: .public): \(segmented.segments.count) segments, \(segmented.segments.map(\.durationMilliseconds).reduce(0, +)) ms of \(recording.durationMilliseconds) ms to the engine"
      )
      let wearer = profile()
      input = EngineInput(
        noteID: noteID,
        segments: segmented.segments,
        durationMilliseconds: recording.durationMilliseconds,
        mode: recording.mode,
        recordedAt: note.recordedAt,
        timeZone: timeZone(),
        wearerName: wearer.name,
        wearerRole: wearer.role,
        vocabulary: TranscriptionKeywords.make(
          wearerName: wearer.name,
          attendees: event?.context.attendees ?? [],
          vocabulary: wearer.vocabulary,
          learnedTerms: try learnedTerms()),
        marks: markContexts
      )
      result = try await engine.makeNote(from: input)
    } catch {
      try engineFailed(note, error)
      return
    }

    note.mode = recording.mode.resolved(
      durationMilliseconds: recording.durationMilliseconds,
      classification: result.draft.mode)
    store(
      result.draft, mappedThrough: offsetMap, timeZone: input.timeZone, marks: markContexts,
      in: note)
    note.calendarEvent = event?.context
    note.series = try series(of: event)
    note.failedAttempts = 0
    note.processedAt = now()
    note.usage = result.usage
    note.status = .ready
    try modelContext.save()
    log.info(
      "Note \(noteID, privacy: .public) ready, audio \(result.usage.audioSeconds) s"
    )

    await watch?.send(Delivery(note, audioDirectory: audioDirectory))
    // A Note made again keeps the deliveries that already succeeded, and is
    // not sent to those Destinations twice.
    var records = note.deliveries.filter(\.succeeded)
    for destination in destinations
    where !records.contains(where: { $0.destination == destination.id }) {
      guard await destination.isEnabled() else { continue }
      if let record = await deliver(
        Delivery(note, audioDirectory: audioDirectory), to: destination)
      {
        records.append(record)
      }
    }
    for destination in ruleTargets(of: note)
    where !records.contains(where: { $0.destination == destination.id }) {
      if let record = await deliver(
        Delivery(note, audioDirectory: audioDirectory), to: destination)
      {
        records.append(record)
      }
    }
    note.deliveries = records
    try modelContext.save()

    do {
      try enforceRetention()
    } catch {
      log.error("Audio retention failed after note \(noteID, privacy: .public)")
    }
  }

  /// The Destinations the Wearer's Rules send this Note to, each once, in the
  /// order of the Rules. A Rule whose Destination is not there is skipped.
  private func ruleTargets(of note: Note) -> [any Destination] {
    var targets: [any Destination] = []
    for rule in rules() where rule.matches(note) {
      guard let destination = destinations.first(where: { $0.id == rule.destination }),
        !targets.contains(where: { $0.id == destination.id })
      else { continue }
      targets.append(destination)
    }
    return targets
  }

  /// The calendar event the Recording overlapped, if the Wearer shares a
  /// calendar. Without access to one, there is simply no event.
  private func calendarEvent(of recording: Recording) async -> CalendarEvent? {
    guard let calendar = calendar() else { return nil }
    let span = DateInterval(
      start: recording.startedAt,
      duration: Double(recording.durationMilliseconds) / 1_000)
    return CalendarEvent.overlapping(
      span, in: await calendar.events(from: span.start, to: span.end))
  }

  /// The Series of a recurring event, made when its first Note arrives; nil
  /// for an event that happens once and for no event.
  private func series(of event: CalendarEvent?) throws -> Series? {
    guard let event, let eventID = event.seriesID else { return nil }
    if let existing = try modelContext.fetch(
      FetchDescriptor<Series>(predicate: #Predicate { $0.eventID == eventID })
    ).first {
      return existing
    }
    let series = Series(eventID: eventID, title: event.title)
    modelContext.insert(series)
    return series
  }

  /// A network-like failure queues the Note for its next attempt; any other
  /// failure, or the last attempt, fails it. The audio stays either way.
  private func engineFailed(_ note: Note, _ error: any Error) throws {
    note.failedAttempts += 1
    if let error = error as? EngineError, error.isRetryable,
      let delay = backoff.delay(afterAttempt: note.failedAttempts)
    {
      note.status = .queued
      note.retryAt = now().addingTimeInterval(delay)
      log.error(
        "Engine failed for note \(note.id, privacy: .public), attempt \(note.failedAttempts), next in \(Int(delay)) s"
      )
    } else {
      note.status = .failed
      note.retryAt = nil
      log.error(
        "Engine failed for note \(note.id, privacy: .public), attempt \(note.failedAttempts)")
    }
    try modelContext.save()
    report(note)
  }

  /// Tells the Watch where a Note that is not ready yet stands.
  private func report(_ note: Note) {
    watch?.report(
      WatchNote(
        noteID: note.id,
        recordedAt: note.recordedAt,
        title: note.title,
        oneLiner: note.oneLiner,
        mode: note.mode,
        isPartial: note.isPartial,
        items: [],
        status: note.status
      ))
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

  /// Delivers a ready Note to one Destination because the Wearer asked, such
  /// as from the Watch, even when its off switch is set. A Note the
  /// Destination already has is not delivered again; a failed delivery is
  /// tried again and its record replaced.
  public func deliver(noteID: UUID, to destinationID: DestinationID) async throws {
    guard let destination = destinations.first(where: { $0.id == destinationID }),
      let note = try note(noteID), note.status == .ready,
      !note.deliveries.contains(where: { $0.destination == destinationID && $0.succeeded })
    else { return }
    guard
      let record = await deliver(Delivery(note, audioDirectory: audioDirectory), to: destination)
    else { return }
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
    return DeliveryRecord(destination: destination.id, succeeded: status == .delivered)
  }

  /// Fixes a word the Engine misheard in one Segment of a Note's transcript,
  /// and remembers the right word so later Recordings listen for it. Replaces
  /// whole words only. A Segment that does not contain `heard` is left alone
  /// and nothing is learned.
  public func correct(noteID: UUID, segmentID: Int, heard: String, meant: String) throws {
    let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let note = try note(noteID), !heard.isEmpty,
      let meant = TranscriptionKeywords.sanitised(meant),
      let index = note.segments.firstIndex(where: { $0.id == segmentID }),
      let corrected = note.segments[index].text.replacingWholeWord(heard, with: meant)
    else { return }
    note.segments[index].text = corrected
    try learn(meant)
    try modelContext.save()
    log.info("Corrected a word in note \(noteID, privacy: .public)")
  }

  /// Adds `term`, or makes an already learned one (in any case) the newest.
  private func learn(_ term: String) throws {
    let known = try modelContext.fetch(FetchDescriptor<LearnedTerm>())
      .first { $0.text.caseInsensitiveCompare(term) == .orderedSame }
    if let known {
      known.learnedAt = now()
    } else {
      modelContext.insert(LearnedTerm(text: term, learnedAt: now()))
    }
  }

  /// The terms the Wearer has corrected, newest first.
  private func learnedTerms() throws -> [String] {
    try modelContext.fetch(
      FetchDescriptor<LearnedTerm>(sortBy: [SortDescriptor(\.learnedAt, order: .reverse)])
    ).map(\.text)
  }

  /// Deletes a Note the Wearer discarded, with its Recording audio and its
  /// received Chunks, and remembers its ID so neither a relaunch nor a Chunk
  /// the Watch sends again brings it back.
  public func delete(noteID: UUID) throws {
    if let note = try note(noteID) {
      try removeAudio(of: note)
      modelContext.delete(note)
    }
    if try !wasDeleted(noteID) {
      modelContext.insert(DeletedNote(noteID: noteID, deletedAt: now()))
    }
    try modelContext.save()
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
    marks: [MarkContext],
    in note: Note
  ) {
    note.title = draft.title
    note.oneLiner = draft.oneLiner
    note.segments = draft.segments(mappedThrough: offsetMap)
    note.items = draft.validatedItems(
      mappedThrough: offsetMap, recordedAt: note.recordedAt, timeZone: timeZone
    )
    .enumerated().map { Item(position: $0.offset, content: $0.element) }
    note.flaggedMarks = draft.validatedFlags(for: marks)
  }

  private func wasDeleted(_ noteID: UUID) throws -> Bool {
    try modelContext.fetchCount(
      FetchDescriptor<DeletedNote>(predicate: #Predicate { $0.noteID == noteID })) > 0
  }

  private func note(_ noteID: UUID) throws -> Note? {
    try modelContext.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })).first
  }

  private func insertNote(_ noteID: UUID, recordedAt: Date) throws -> Note {
    let note = Note(id: noteID, recordedAt: recordedAt)
    note.lastChunkAt = now()
    modelContext.insert(note)
    try modelContext.save()
    return note
  }
}

extension String {
  /// This text with every whole-word occurrence of `word` replaced, or nil
  /// when there is none. A word is whole when no letter or digit touches it.
  fileprivate func replacingWholeWord(_ word: String, with replacement: String) -> String? {
    guard let expression = NSRegularExpression.wholeWord(word), expression.matches(in: self)
    else { return nil }
    return expression.stringByReplacingMatches(
      in: self, range: NSRange(startIndex..., in: self),
      withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
  }
}
