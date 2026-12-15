import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// The long route through the pipeline: how auto Mode is resolved, how Items
/// are checked, and how due dates are placed on the calendar.
@Suite struct MeetingNoteTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(
    _ engine: any Engine,
    timeZone: TimeZone = .gmt
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [],
      timeZone: { timeZone }
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  /// Runs one Recording of `milliseconds` of speech, chosen in `mode`,
  /// through a pipeline whose Engine returns `draft`.
  @MainActor func note(
    milliseconds: Int,
    mode: Mode,
    draft: NoteDraft,
    timeZone: TimeZone = .gmt
  ) async throws -> Note {
    let chunks = try Fixture.speechChunks(milliseconds: milliseconds, mode: mode) { _ in true }
    let pipeline = pipeline(ScriptedEngine(draft: draft), timeZone: timeZone)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return try #require(try storedNote(chunks[0].metadata.recording.noteID))
  }

  // MARK: - Auto Mode

  struct ModeCase: Sendable, CustomTestStringConvertible {
    let chosen: Mode
    let seconds: Int
    let classified: Mode
    let expected: Mode
    var testDescription: String {
      "\(chosen) \(seconds) s classified \(classified) -> \(expected)"
    }
  }

  @Test(arguments: [
    // Auto and short: a memo, whatever the Engine thought.
    ModeCase(chosen: .auto, seconds: 30, classified: .meeting, expected: .memo),
    ModeCase(chosen: .auto, seconds: 119, classified: .lecture, expected: .memo),
    // Auto and long: the Engine's classification, lecture or else meeting.
    ModeCase(chosen: .auto, seconds: 125, classified: .lecture, expected: .lecture),
    ModeCase(chosen: .auto, seconds: 125, classified: .meeting, expected: .meeting),
    ModeCase(chosen: .auto, seconds: 125, classified: .memo, expected: .meeting),
    // A Mode the Wearer chose stays.
    ModeCase(chosen: .meeting, seconds: 125, classified: .lecture, expected: .meeting),
    ModeCase(chosen: .lecture, seconds: 30, classified: .memo, expected: .lecture),
  ])
  @MainActor func autoModeIsResolvedAfterTheRecording(_ test: ModeCase) async throws {
    let draft = NoteDraft(
      title: "t", oneLiner: "o", mode: test.classified, items: [],
      segments: [Fixture.segment(0)])

    let note = try await note(milliseconds: test.seconds * 1000, mode: test.chosen, draft: draft)

    #expect(note.status == .ready)
    #expect(note.mode == test.expected)
  }

  // MARK: - Owner and confidence

  @Test @MainActor func anItemWithAnUnknownOwnerIsNeverMoreThanHalfSure() async throws {
    let draft = Fixture.draft(items: [
      Fixture.item(.commitment, "Someone will book the room.", owner: .unknown, confidence: 0.9),
      Fixture.item(.ask, "Send the budget.", owner: .unknown, confidence: 0.3),
      Fixture.item(.commitment, "I will send the deck.", owner: .me, confidence: 0.9),
    ])

    let note = try await note(milliseconds: 5_000, mode: .meeting, draft: draft)

    #expect(note.orderedItems.map(\.confidence) == [0.5, 0.3, 0.9])
  }

  // MARK: - Due dates

  /// Wednesday 2026-12-16, 01:00 in Ho Chi Minh City: still Tuesday in UTC.
  static let recordedAt = Date(timeIntervalSince1970: 1_797_357_600)
  static let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt

  struct DueCase: Sendable, CustomTestStringConvertible {
    let spoken: SpokenDate?
    /// yyyy-MM-dd in Ho Chi Minh City, or nil.
    let expected: String?
    var testDescription: String { "\(String(describing: spoken)) -> \(expected ?? "none")" }
  }

  @Test(arguments: [
    DueCase(spoken: nil, expected: nil),
    DueCase(spoken: .ambiguous, expected: nil),
    DueCase(spoken: .daysAfterRecording(0), expected: "2026-12-16"),
    DueCase(spoken: .daysAfterRecording(1), expected: "2026-12-17"),
    DueCase(spoken: .daysAfterRecording(14), expected: "2026-12-30"),
    DueCase(spoken: .daysAfterRecording(-1), expected: nil),
    // "Friday" said on a Wednesday is this week's Friday.
    DueCase(spoken: .weekday(6, weeksAhead: 0), expected: "2026-12-18"),
    // "Monday" is the coming Monday; "Friday next week" a week later.
    DueCase(spoken: .weekday(2, weeksAhead: 0), expected: "2026-12-21"),
    DueCase(spoken: .weekday(6, weeksAhead: 1), expected: "2026-12-25"),
    // "Wednesday" said on a Wednesday could be today or next week.
    DueCase(spoken: .weekday(4, weeksAhead: 0), expected: nil),
    DueCase(spoken: .weekday(4, weeksAhead: 1), expected: "2026-12-23"),
    DueCase(spoken: .weekday(9, weeksAhead: 0), expected: nil),
    // A day without a year is the next one on or after the Recording.
    DueCase(spoken: .date(year: nil, month: 3, day: 31), expected: "2027-03-31"),
    DueCase(spoken: .date(year: nil, month: 12, day: 16), expected: "2026-12-16"),
    DueCase(spoken: .date(year: 2027, month: 1, day: 5), expected: "2027-01-05"),
    DueCase(spoken: .date(year: nil, month: 2, day: 30), expected: nil),
  ])
  @MainActor func spokenDatesAreResolvedAgainstWhenAndWhereTheRecordingWasMade(
    _ test: DueCase
  ) async throws {
    let chunks = try Fixture.speechChunks(
      milliseconds: 5_000, mode: .meeting, startedAt: Self.recordedAt
    ) { _ in true }
    let item = Fixture.item(.commitment, "I will send the deck.", due: test.spoken)
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft(items: [item])) },
      destinations: [],
      // The Chunks reach the iPhone days later; the Recording's start counts.
      now: { Self.recordedAt.addingTimeInterval(3 * 86_400) },
      timeZone: { Self.saigon }
    )
    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    let due = try #require(note.orderedItems.first).due
    #expect(due.map { Self.day($0) } == test.expected)
  }

  static func day(_ date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = saigon
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    // A due date is the start of its day where the Recording was made.
    guard parts.hour == 0, parts.minute == 0 else { return "not midnight" }
    return String(
      format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }
}
