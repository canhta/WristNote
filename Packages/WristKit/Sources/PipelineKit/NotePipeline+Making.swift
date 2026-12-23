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
    guard let note = try note(noteID), note.status == .queued, let recording = note.recording
    else { return }

    let engine: any Engine
    do {
      engine = try self.engine()
    } catch {
      log.info(
        "Note \(noteID, privacy: .public) queued, the Engine can't run: \(String(describing: error), privacy: .public)"
      )
      report(note)
      try await notifyWaiting(note, because: .blocked(error.reason(), remedy: error.remedy))
      return
    }
    // Set before the first suspension, so a second call finds it taken.
    note.status = .processing
    note.retryAt = nil
    note.waitsForNetwork = false
    try modelContext.save()
    report(note)

    let segmentFolder = FileManager.default.temporaryDirectory
      .appending(path: "Segments", directoryHint: .isDirectory)
      .appending(path: noteID.uuidString, directoryHint: .isDirectory)
    defer { removeSegmentAudio(at: segmentFolder) }
    let input: EngineInput
    var result: EngineResult
    var template: ResolvedTemplate
    let offsetMap: OffsetMap
    let markContexts: [MarkContext]
    let event = await calendarEvent(of: recording)
    do {
      template = try resolveTemplate(for: note, recording: recording, event: event)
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
        marks: markContexts,
        eventTitle: event?.title ?? "",
        noteLanguage: wearer.noteLanguage
      )
      // Extraction never sees the Template: the Items are the same whatever
      // Template is resolved (ADR-0012).
      result = try await engine.makeNote(from: input)
      // Once the Mode and the words are known, a Rule or Mode default may
      // pick another Template; the summary pass writes the sections it asks
      // for, and Default asks for none.
      let mode = recording.mode.resolved(
        durationMilliseconds: recording.durationMilliseconds,
        classification: result.draft.mode)
      if let refined = try refinedTemplate(
        template, draft: result.draft, mode: mode, recording: recording, event: event)
      {
        template = refined
      }
      result = try await engine.addingSections(
        to: result, noteID: noteID, mode: mode, noteLanguage: wearer.noteLanguage,
        template: template.template)
    } catch {
      try await engineFailed(note, error)
      return
    }

    note.mode = recording.mode.resolved(
      durationMilliseconds: recording.durationMilliseconds,
      classification: result.draft.mode)
    store(
      result.draft, mappedThrough: offsetMap, timeZone: input.timeZone, marks: markContexts,
      in: note)
    note.appliedTemplate = template.applied
    note.calendarEvent = event?.context
    note.series = try series(of: event)
    note.failedAttempts = 0
    note.processedAt = now()
    note.usage = result.usage
    note.stages = result.stages
    note.problem = nil
    note.status = .ready
    note.notifiedWaiting = false
    try modelContext.save()
    await notifier?.remove([NoteNotificationContent.waitingIdentifier(noteID)])
    log.info(
      "Note \(noteID, privacy: .public) ready, audio \(result.usage.audioSeconds) s"
    )

    try await deliverReadyNote(note)

    do {
      try enforceRetention()
    } catch {
      log.error("Audio retention failed after note \(noteID, privacy: .public)")
    }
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

  /// Tells the Watch where a Note that is not ready yet stands.
  func report(_ note: Note) {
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

  /// Splits the Recording audio into Segments off the actor: decoding a long
  /// Recording takes a while.
  func segment(_ audio: URL, into folder: URL) async throws -> SegmentedAudio {
    let segmenter = segmenter
    return try await Task.detached { try segmenter.segment(audio, into: folder) }.value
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
    note.title = draft.title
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
