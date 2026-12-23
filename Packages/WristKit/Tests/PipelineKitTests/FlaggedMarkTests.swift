import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// What the Wearer's Marks become: one flagged entry per Mark, with Evidence
/// from the speech around it.
@Suite struct FlaggedMarkTests {
  /// Speech for the first 20 s of every 100 s: Segments 0, 1 and 2 around
  /// 0 s, 100 s and 200 s.
  static let recordingMilliseconds = 220_000
  static func isSpeech(_ milliseconds: Int) -> Bool { milliseconds % 100_000 < 20_000 }

  /// Mark 1 falls in a long silence; the others fall in speech.
  static let marks = [10_000, 60_000, 105_000, 130_000, 215_000]

  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(engine: @escaping @Sendable () throws(EngineSelection.Block) -> any Engine)
    -> NotePipeline
  {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: engine,
      destinations: []
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  func draft(flags: [DraftFlag]) -> NoteDraft {
    NoteDraft(
      title: "Standup", oneLiner: "One line.", mode: .meeting, items: [],
      segments: [Fixture.segment(0), Fixture.segment(1), Fixture.segment(2)],
      flags: flags)
  }

  func chunks(marks: [Int] = FlaggedMarkTests.marks) throws -> [Chunk] {
    try Fixture.speechChunks(
      milliseconds: Self.recordingMilliseconds, marks: marks, speech: Self.isSpeech)
  }

  @Test @MainActor func eachMarkWithSpeechAroundItGetsOneFlaggedEntryWithEvidenceNearIt()
    async throws
  {
    let engine = ScriptedEngine(
      draft: draft(flags: [
        DraftFlag(markIndex: 0, summary: "Pricing was the open question."),
        DraftFlag(markIndex: 2, summary: "Lan owns the vendor call."),
        DraftFlag(markIndex: 3, summary: "Vendor call moved to Friday."),
        DraftFlag(markIndex: 4, summary: "Budget is frozen."),
      ]))
    let pipeline = pipeline { engine }
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.status == .ready)
    #expect(note.flaggedMarks.map(\.markMilliseconds) == [10_000, 105_000, 130_000, 215_000])
    #expect(
      note.flaggedMarks.map(\.summary) == [
        "Pricing was the open question.", "Lan owns the vendor call.",
        "Vendor call moved to Friday.", "Budget is frozen.",
      ])
    #expect(note.flaggedMarks.map(\.evidence.segmentIDs) == [[0], [1], [1], [2]])
  }

  @Test @MainActor func theFlaggedMarksReachTheWatchAndWholeNoteDestinationsButNotItemOnesOnly()
    async throws
  {
    let engine = ScriptedEngine(
      draft: draft(flags: [
        DraftFlag(markIndex: 0, summary: "Pricing was the open question."),
        DraftFlag(markIndex: 3, summary: "Vendor call moved to Friday."),
      ]))
    let wholeNote = ScriptedDestination("files")
    let itemsOnly = ScriptedDestination("reminders", takesToDos: true)
    let watch = FakeWatch()
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [wholeNote, itemsOnly],
      watch: watch
    )
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }

    let summaries = ["Pricing was the open question.", "Vendor call moved to Friday."]
    #expect(wholeNote.deliveries.map { $0.flaggedMarks.map(\.summary) } == [summaries])
    #expect(watch.notes.map { $0.flaggedMarks.map(\.summary) } == [summaries])
    #expect(itemsOnly.deliveries.isEmpty)
  }

  @Test @MainActor func theEngineIsToldWhichSegmentsSitWithin20SecondsOfEachMark() async throws {
    let engine = ScriptedEngine(draft: draft(flags: []))
    let pipeline = pipeline { engine }
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }

    let marks = try #require(await engine.inputs.first?.marks)
    #expect(marks.map(\.index) == [0, 2, 3, 4])
    #expect(marks.map(\.milliseconds) == [10_000, 105_000, 130_000, 215_000])
    #expect(marks.map(\.segmentIDs) == [[0], [1], [1], [2]])
  }

  @Test @MainActor func aFlagForAMarkWithNothingSaidAroundItOrNoSuchMarkIsDropped() async throws {
    let engine = ScriptedEngine(
      draft: draft(flags: [
        DraftFlag(markIndex: 1, summary: "Invented in a silence."),
        DraftFlag(markIndex: 99, summary: "No such Mark."),
        DraftFlag(markIndex: -1, summary: "Not a Mark either."),
        DraftFlag(markIndex: 0, summary: "A real one."),
      ]))
    let pipeline = pipeline { engine }
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.flaggedMarks.map(\.summary) == ["A real one."])
  }

  @Test @MainActor
  func aFlagForAMarkWhoseSegmentsHoldNoSpeechNeverReachesTheNoteTheWatchOrADestination()
    async throws
  {
    let engine = ScriptedEngine(
      draft: NoteDraft(
        title: "Standup", oneLiner: "One line.", mode: .meeting, items: [],
        segments: [Fixture.segment(0), Fixture.segment(1, "  \n"), Fixture.segment(2)],
        flags: [
          DraftFlag(markIndex: 0, summary: "Pricing was the open question."),
          DraftFlag(markIndex: 2, summary: "I didn’t say anything in this segment."),
          DraftFlag(markIndex: 3, summary: "Nothing was said."),
          DraftFlag(markIndex: 4, summary: "Budget is frozen."),
        ]))
    let destination = ScriptedDestination("files")
    let watch = FakeWatch()
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [destination],
      watch: watch
    )
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }

    let summaries = ["Pricing was the open question.", "Budget is frozen."]
    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.flaggedMarks.map(\.summary) == summaries)
    #expect(destination.deliveries.map { $0.flaggedMarks.map(\.summary) } == [summaries])
    #expect(watch.notes.map { $0.flaggedMarks.map(\.summary) } == [summaries])
  }

  @Test @MainActor func aMarkIsFlaggedOnceAndABlankSummaryIsNotAnEntry() async throws {
    let engine = ScriptedEngine(
      draft: draft(flags: [
        DraftFlag(markIndex: 0, summary: "First wins."),
        DraftFlag(markIndex: 0, summary: "A second take on the same Mark."),
        DraftFlag(markIndex: 2, summary: "   \n"),
      ]))
    let pipeline = pipeline { engine }
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.flaggedMarks.map(\.summary) == ["First wins."])
  }

  @Test @MainActor func marksSurviveChunksArrivingOutOfOrderAndTwice() async throws {
    let engine = ScriptedEngine(
      draft: draft(flags: [
        DraftFlag(markIndex: 0, summary: "One."), DraftFlag(markIndex: 2, summary: "Two."),
      ]))
    let pipeline = pipeline { engine }
    let chunks = try chunks()
    for chunk in chunks.reversed() + chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.flaggedMarks.map(\.markMilliseconds) == [10_000, 105_000])
    #expect(await engine.inputs.count == 1)
  }

  @Test @MainActor func aRecordingWithoutMarksHasNoFlaggedEntries() async throws {
    let engine = ScriptedEngine(
      draft: draft(flags: [DraftFlag(markIndex: 0, summary: "From nowhere.")]))
    let pipeline = pipeline { engine }
    let chunks = try chunks(marks: [])
    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.flaggedMarks.isEmpty)
    #expect(await engine.inputs.first?.marks.isEmpty == true)
  }

  @Test @MainActor func aNoteWaitingForAnEngineStillFlagsItsMarksWhenItRuns() async throws {
    let engine = ScriptedEngine(draft: draft(flags: [DraftFlag(markIndex: 0, summary: "Kept.")]))
    let ready = Changeable(false)
    let pipeline = pipeline(engine: orNeedsKey { ready.current ? engine : nil })
    let chunks = try chunks()
    for chunk in chunks { try await pipeline.receive(chunk) }
    #expect(try storedNote(chunks[0].metadata.recording.noteID)?.status == .queued)

    ready.current = true
    try await pipeline.processQueuedNotes()

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.status == .ready)
    #expect(note.flaggedMarks.map(\.summary) == ["Kept."])
  }
}

/// A Recording that gave notice says so on its Note.
@Suite struct NoticeGivenTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  @MainActor func note(noticeGiven: Bool) async throws -> Note {
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: []
    )
    let chunks = try Fixture.speechChunks(
      milliseconds: 65_000, noticeGiven: noticeGiven, speech: { _ in true })
    for chunk in chunks.reversed() { try await pipeline.receive(chunk) }
    let noteID = chunks[0].metadata.recording.noteID
    return try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
  }

  @Test @MainActor func theNoteRecordsThatNoticeWasGiven() async throws {
    let note = try await note(noticeGiven: true)

    #expect(note.status == .ready)
    #expect(note.noticeGiven)
  }

  @Test @MainActor func theNoteRecordsNoNoticeWhenNoneWasGiven() async throws {
    let note = try await note(noticeGiven: false)

    #expect(note.status == .ready)
    #expect(note.noticeGiven == false)
  }
}
