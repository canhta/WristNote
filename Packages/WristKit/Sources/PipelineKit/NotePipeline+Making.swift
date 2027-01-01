import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import TransferKit
import os

/// Making a Note: the Engine run on a reassembled Recording, its draft
/// validated and stored, and the Watch told where the Note stands.
extension NotePipeline {
  /// Turns a queued Note's reassembled Recording into its content with the
  /// Engine, or leaves it queued, and says why, while no Engine can run.
  func makeNote(_ noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .queued, note.recording != nil
    else { return }

    let engine: any Engine
    do {
      engine = try self.engine()
    } catch {
      log.info(
        "Note \(noteID, privacy: .public) queued, the Engine can't run: \(String(describing: error), privacy: .public)"
      )
      report(note, blockedBy: error)
      try await notifyWaiting(note, because: .blocked(error.reason(), remedy: error.remedy))
      return
    }
    // Set before the first suspension, so a second call finds it taken.
    note.status = .processing
    note.retryAt = nil
    note.waitsForNetwork = false
    try modelContext.save()
    report(note)

    let run = try await awaiting(noteID, in: .processing) {
      beingMade.insert(noteID)
      defer { beingMade.remove(noteID) }
      return try await write(noteID, with: engine)
    }
    guard let run else { return }
    switch run.outcome {
    case .success(let written):
      try await finish(run.note, written)
    case .failure(let error):
      try await engineFailed(run.note, error)
      _ = try await makeAgainIfMoreArrived(noteID)
    }
  }

  /// Stores what the Engine wrote and delivers the ready Note, or makes it
  /// again when more of its Recording arrived during the run.
  private func finish(_ note: Note, _ written: WrittenNote) async throws {
    let noteID = note.id
    let result = written.result
    note.mode = written.mode
    store(
      result.draft, mappedThrough: written.offsetMap, timeZone: written.timeZone,
      marks: written.marks, in: note)
    note.appliedTemplate = written.template.applied
    note.calendarEvent = written.event?.context
    note.series = try series(of: written.event)
    note.failedAttempts = 0
    note.processedAt = now()
    note.usage = result.usage
    note.stages = result.stages
    nameIfUnwritten(note, event: written.event)
    note.problem = written.sectionsProblem
    note.status = .ready
    note.isDeliveryPending = true
    note.notifiedWaiting = false
    try modelContext.save()
    log.info(
      "Note \(noteID, privacy: .public) ready, audio \(result.usage.audioSeconds) s"
    )
    // Before the first suspension, so a launch does not deliver it as well.
    beingDelivered.insert(noteID)
    defer { beingDelivered.remove(noteID) }
    await notifier?.remove([NoteNotificationContent.waitingIdentifier(noteID)])

    // Before the Note is delivered or its audio deleted.
    if try await makeAgainIfMoreArrived(noteID) { return }
    try await deliverReadyNote(noteID)

    do {
      try enforceRetention()
    } catch {
      log.error("Audio retention failed after note \(noteID, privacy: .public)")
    }
  }

  /// Gives a Note nothing wrote a title that tells it from the others: its
  /// event's, or the transcript's first words. An imported Note keeps its
  /// file's name.
  private func nameIfUnwritten(_ note: Note, event: CalendarEvent?) {
    guard note.segments.hasWords, note.stages.map({ $0.writing == nil }) == true else { return }
    if note.source == .imported, !note.title.isEmpty { return }
    let eventTitle = event?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    note.title = eventTitle.isEmpty ? note.segments.openingWords : eventTitle
  }

  /// What an Engine run made of a Recording, before any of it is stored.
  struct WrittenNote {
    var result: EngineResult
    var mode: Mode
    var template: ResolvedTemplate
    var event: CalendarEvent?
    var offsetMap: OffsetMap
    var marks: [MarkContext]
    var timeZone: TimeZone
    /// Why the summary pass failed; the Note goes without its sections.
    var sectionsProblem: NoteProblem?
  }

  /// Runs the Engine on a processing Note's Recording. Stores nothing, and
  /// sends the Engine nothing more once the Note is deleted or moves on.
  private func write(_ noteID: UUID, with engine: any Engine) async throws -> WrittenNote {
    let segmentFolder = FileManager.default.temporaryDirectory
      .appending(path: "Segments", directoryHint: .isDirectory)
      .appending(path: noteID.uuidString, directoryHint: .isDirectory)
    defer { removeSegmentAudio(at: segmentFolder) }

    let event = await calendarEvent(of: try processingNote(noteID).recording)
    let (note, recording) = try processingNote(noteID)
    var template = try resolveTemplate(for: note, recording: recording, event: event)
    let recordedAt = note.recordedAt
    let recordedMode = recording.mode
    let durationMilliseconds = recording.durationMilliseconds
    let markMilliseconds = recording.markMilliseconds

    let segmented = try await segment(
      audioDirectory.appending(path: recording.audioFileName), into: segmentFolder)
    _ = try processingNote(noteID)
    let marks = FlaggedMarks.contexts(
      marks: markMilliseconds, segments: segmented.segments, mappedThrough: segmented.offsetMap)
    log.info(
      "Note \(noteID, privacy: .public): \(segmented.segments.count) segments, \(segmented.segments.map(\.durationMilliseconds).reduce(0, +)) ms of \(durationMilliseconds) ms to the engine"
    )
    let wearer = profile()
    let input = EngineInput(
      noteID: noteID,
      segments: segmented.segments,
      durationMilliseconds: durationMilliseconds,
      mode: recordedMode,
      recordedAt: recordedAt,
      timeZone: timeZone(),
      wearerName: wearer.name,
      wearerRole: wearer.role,
      vocabulary: TranscriptionKeywords.make(
        wearerName: wearer.name,
        attendees: event?.context.attendees ?? [],
        vocabulary: wearer.vocabulary,
        learnedTerms: try learnedTerms()),
      marks: marks,
      eventTitle: event?.title ?? "",
      noteLanguage: wearer.noteLanguage
    )
    // Extraction never sees the Template: the Items are the same whatever
    // Template is resolved (ADR-0012).
    var result = try await engine.makeNote(from: input)
    _ = try processingNote(noteID)
    // Once the Mode and the words are known, a Rule or Mode default may
    // pick another Template; the summary pass writes the sections it asks
    // for, and Default asks for none.
    let mode = recordedMode.resolved(
      durationMilliseconds: durationMilliseconds, classification: result.draft.mode)
    if let refined = try refinedTemplate(template, draft: result.draft, mode: mode, event: event) {
      template = refined
    }
    // A Note without them is worth more than none, made again from the audio.
    var sectionsProblem: NoteProblem?
    do {
      result = try await engine.addingSections(
        to: result, noteID: noteID, mode: mode, noteLanguage: wearer.noteLanguage,
        template: template.template)
    } catch  where !Task.isCancelled {
      sectionsProblem = error.noteProblem
      log.error(
        "Note \(noteID, privacy: .public) has no sections: \(String(describing: type(of: error)), privacy: .public)"
      )
    }
    return WrittenNote(
      result: result, mode: mode, template: template, event: event,
      offsetMap: segmented.offsetMap, marks: marks, timeZone: input.timeZone,
      sectionsProblem: sectionsProblem)
  }

  /// A Note the Engine is working on, with its Recording, as they are now.
  /// Throws when the Note was deleted or moved on, which ends its run.
  private func processingNote(_ noteID: UUID) throws -> (note: Note, recording: Recording) {
    guard let note = try note(noteID), note.status == .processing, let recording = note.recording
    else { throw CancellationError() }
    return (note, recording)
  }

  /// The calendar event the Recording overlapped, if the Wearer shares a
  /// calendar. Without access to one, there is simply no event.
  func calendarEvent(of recording: Recording) async -> CalendarEvent? {
    guard let calendar = calendar() else { return nil }
    let span = DateInterval(
      start: recording.startedAt,
      duration: Double(recording.durationMilliseconds) / 1_000)
    return CalendarEvent.overlapping(
      span, in: await calendar.events(from: span.start, to: span.end))
  }

  /// The Series of a recurring event, made when its first Note arrives; nil
  /// for an event that happens once and for no event.
  func series(of event: CalendarEvent?) throws -> Series? {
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
  func engineFailed(_ note: Note, _ error: any Error) async throws {
    note.failedAttempts += 1
    note.problem = (error as? EngineError)?.problem ?? .other
    if let error = error as? EngineError, error.isRetryable,
      let delay = backoff.delay(afterAttempt: note.failedAttempts)
    {
      note.status = .queued
      note.retryAt = now().addingTimeInterval(delay)
      note.waitsForNetwork = error == .network
      log.error(
        "Engine failed for note \(note.id, privacy: .public), attempt \(note.failedAttempts), next in \(Int(delay)) s"
      )
    } else {
      note.status = .failed
      note.retryAt = nil
      note.waitsForNetwork = false
      log.error(
        "Engine failed for note \(note.id, privacy: .public), attempt \(note.failedAttempts)")
    }
    try modelContext.save()
    report(note)
    try await notifyWaiting(
      note, because: .problem(note.problem ?? .other, retries: note.status == .queued))
  }

  /// Tells the Wearer once that a Note waits or failed, and why: not again on
  /// a later attempt, so a Note that keeps failing does not keep alerting.
  func notifyWaiting(_ note: Note, because wait: NoteWait) async throws {
    guard let notifier, !note.notifiedWaiting else { return }
    note.notifiedWaiting = true
    try modelContext.save()
    await notifier.post(
      .waiting(
        noteID: note.id, mode: note.mode, recordedAt: note.recordedAt, because: wait,
        now: now(), calendar: wearerCalendar))
  }

  /// The Gregorian calendar where the Wearer is, for the dates they read.
  var wearerCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone()
    return calendar
  }

  /// Tells the Watch where a Note that is not ready yet stands. A blocked
  /// Note is looked at every minute, so it is told of again only when what
  /// the Watch shows, or the block, has changed.
  func report(_ note: Note, blockedBy block: EngineSelection.Block? = nil) {
    let status = WatchNote(
      noteID: note.id,
      recordedAt: note.recordedAt,
      title: note.title,
      oneLiner: note.oneLiner,
      mode: note.mode,
      isPartial: note.isPartial,
      items: [],
      status: note.status
    )
    let blocked = block.map { BlockedReport(status: status, block: $0) }
    if let blocked, blocked == blockedReports[note.id] { return }
    blockedReports[note.id] = blocked
    watch?.report(status)
  }

  /// Splits the Recording audio into Segments off the actor: decoding a long
  /// Recording takes a while. When the voices cannot be told apart the Note is
  /// made without speakers rather than not at all.
  func segment(_ audio: URL, into folder: URL) async throws -> SegmentedAudio {
    var turns: [SpeakerTurn] = []
    do {
      turns = try await speakers?.turns(in: audio) ?? []
    } catch  where !Task.isCancelled {
      log.error("No speakers found: \(String(describing: type(of: error)), privacy: .public)")
    }
    let segmenter = segmenter
    return try await Task.detached { [turns] in
      try segmenter.segment(audio, turns: turns, into: folder)
    }.value
  }

  /// Segment audio is working material for one Engine run; the Recording
  /// audio it came from stays.
  func removeSegmentAudio(at folder: URL) {
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      log.error("Could not remove segment audio \(folder.lastPathComponent, privacy: .public)")
    }
  }

  func store(
    _ draft: NoteDraft,
    mappedThrough offsetMap: OffsetMap,
    timeZone: TimeZone,
    marks: [MarkContext],
    in note: Note
  ) {
    // With no words heard, or nothing written, there is no title: an
    // imported Note keeps its file's name.
    if draft.segments.hasWords, !(draft.title.isEmpty && note.source == .imported) {
      note.title = draft.title
    }
    note.oneLiner = draft.oneLiner
    note.sections = draft.sections.validated
    note.segments = draft.segments(mappedThrough: offsetMap)
    note.items = draft.validatedItems(
      mappedThrough: offsetMap, recordedAt: note.recordedAt, timeZone: timeZone
    )
    .enumerated().map { Item(position: $0.offset, content: $0.element) }
    note.flaggedMarks = draft.validatedFlags(for: marks)
  }
}

extension [Segment] {
  /// The first words said, at most eight, with "…" when there are more: what
  /// an unwritten Note is called.
  fileprivate var openingWords: String {
    let words = sorted { $0.startMilliseconds < $1.startMilliseconds }
      .flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
    return words.prefix(8).joined(separator: " ") + (words.count > 8 ? "…" : "")
  }
}

/// What the Watch was told of a Note no Engine can make, and why none can.
struct BlockedReport: Equatable {
  let status: WatchNote
  let block: EngineSelection.Block
}

extension EngineError {
  /// The problem the Wearer reads for this error.
  var problem: NoteProblem {
    switch self {
    case .unsupportedLanguage: .languageNotSupported
    case .incomplete(reason: "context"): .tooLong
    case .modelUnavailable: .modelNotReady
    case .refused: .refused
    case .network: .noConnection
    case .rateLimited, .serviceUnavailable: .serviceBusy
    case .invalidKey, .quotaExceeded: .keyProblem
    case .rejected, .incomplete, .malformedResponse, .noExtractionModel, .missingPrompt: .other
    }
  }
}
