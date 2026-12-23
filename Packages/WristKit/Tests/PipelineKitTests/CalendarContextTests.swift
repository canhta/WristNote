import EngineKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// A calendar the test fills: what the Wearer's calendars hold, and what the
/// pipeline asked of it.
final class FakeCalendar: CalendarSource {
  private let state: Mutex<[CalendarEvent]>
  private let asked = Mutex<[DateInterval]>([])
  private let grantsAccess: Bool

  init(_ events: [CalendarEvent] = [], grantsAccess: Bool = true) {
    state = Mutex(events)
    self.grantsAccess = grantsAccess
  }

  var queries: [DateInterval] { asked.withLock { $0 } }

  func requestAccess() async throws -> Bool { grantsAccess }

  /// Like EventKit without access: nothing, whatever the calendars hold.
  func events(from start: Date, to end: Date) async -> [CalendarEvent] {
    asked.withLock { $0.append(DateInterval(start: start, end: end)) }
    return grantsAccess ? state.withLock { $0 } : []
  }
}

extension CalendarEvent {
  static func make(
    _ title: String = "Design sync",
    from start: Date,
    minutes: Double = 30,
    attendees: [String] = [],
    allDay: Bool = false,
    seriesID: String? = nil
  ) -> CalendarEvent {
    CalendarEvent(
      title: title, start: start, end: start.addingTimeInterval(minutes * 60),
      isAllDay: allDay, attendees: attendees, seriesID: seriesID)
  }
}

/// Calendar context: which event a Recording overlapped, what it gives the
/// Note and the Engine, and how recurring events group Notes into a Series.
@Suite struct CalendarContextTests {
  let container: ModelContainer
  let directory: URL
  /// When the Recordings of these tests start.
  let startedAt = Date(timeIntervalSince1970: 1_800_000_000)

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(
    _ engine: any Engine,
    calendar: (any CalendarSource)?
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [],
      calendar: { calendar }
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  @MainActor func allSeries() throws -> [Series] {
    try container.mainContext.fetch(FetchDescriptor<Series>())
  }

  struct Recorded {
    let note: Note
    let input: EngineInput
  }

  /// One short Recording that started `offset` seconds after `startedAt`,
  /// run through a pipeline over `calendar`.
  @MainActor func record(
    at offset: TimeInterval = 0,
    calendar: (any CalendarSource)?,
    engine: ScriptedEngine = ScriptedEngine(draft: Fixture.draft())
  ) async throws -> Recorded {
    let chunks = try Fixture.chunks(
      count: 3, mode: .meeting, startedAt: startedAt.addingTimeInterval(offset))
    let pipeline = pipeline(engine, calendar: calendar)
    for chunk in chunks { try await pipeline.receive(chunk) }
    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    return Recorded(note: note, input: try #require(await engine.inputs.last))
  }

  // MARK: - Overlap

  @Test @MainActor func aRecordingDuringAnEventTakesItsTitleAndAttendees() async throws {
    let event = CalendarEvent.make(
      from: startedAt.addingTimeInterval(-600), attendees: ["Linh Tran", "Sam Ortiz"])
    let recorded = try await record(calendar: FakeCalendar([event]))

    #expect(recorded.note.status == .ready)
    #expect(recorded.note.calendarEvent?.title == "Design sync")
    #expect(recorded.note.calendarEvent?.attendees == ["Linh Tran", "Sam Ortiz"])
  }

  @Test @MainActor func theEngineIsGivenTheEventTitle() async throws {
    let event = CalendarEvent.make(from: startedAt.addingTimeInterval(-600))
    let recorded = try await record(calendar: FakeCalendar([event]))

    #expect(recorded.input.eventTitle == "Design sync")
  }

  @Test @MainActor func withoutAnEventTheEngineGetsNoTitle() async throws {
    let recorded = try await record(calendar: FakeCalendar())

    #expect(recorded.input.eventTitle.isEmpty)
  }

  @Test @MainActor func theCalendarIsAskedAboutTheTimeTheRecordingRan() async throws {
    let calendar = FakeCalendar()
    _ = try await record(calendar: calendar)

    let query = try #require(calendar.queries.first)
    #expect(query.start == startedAt)
    #expect(query.duration > 0 && query.duration < 5)
  }

  @Test @MainActor func aRecordingOutsideEveryEventGetsNoContext() async throws {
    let calendar = FakeCalendar([
      .make(from: startedAt.addingTimeInterval(-3_600), minutes: 30),
      .make(from: startedAt.addingTimeInterval(3_600)),
      // Ends the moment the Recording starts: they do not overlap.
      .make("Just ended", from: startedAt.addingTimeInterval(-1_800), minutes: 30),
    ])
    let recorded = try await record(calendar: calendar)

    #expect(recorded.note.calendarEvent == nil)
    #expect(recorded.note.series == nil)
    #expect(recorded.input.vocabulary.isEmpty)
  }

  @Test @MainActor func anEventStartingInTheMiddleOfTheRecordingCounts() async throws {
    let event = CalendarEvent.make("Starts mid-way", from: startedAt.addingTimeInterval(0.2))
    let recorded = try await record(calendar: FakeCalendar([event]))

    #expect(recorded.note.calendarEvent?.title == "Starts mid-way")
  }

  @Test @MainActor func theEventWithTheLongestOverlapWins() async throws {
    let calendar = FakeCalendar([
      .make("Brief", from: startedAt.addingTimeInterval(0.4)),
      .make("Long", from: startedAt.addingTimeInterval(-60)),
      .make("Earlier brief", from: startedAt.addingTimeInterval(-600), minutes: 10.005),
    ])
    let recorded = try await record(calendar: calendar)

    #expect(recorded.note.calendarEvent?.title == "Long")
  }

  @Test @MainActor func anAllDayEventIsNotTheContextOfARecording() async throws {
    let calendar = FakeCalendar([
      .make("Birthday", from: startedAt.addingTimeInterval(-600), allDay: true)
    ])
    let recorded = try await record(calendar: calendar)

    #expect(recorded.note.calendarEvent == nil)
  }

  // MARK: - Attendees as keywords

  @Test @MainActor func attendeesBecomeTheEnginesKeywords() async throws {
    let event = CalendarEvent.make(
      from: startedAt.addingTimeInterval(-60), attendees: ["Linh Tran", "Sam Ortiz"])
    let recorded = try await record(calendar: FakeCalendar([event]))

    #expect(recorded.input.vocabulary == ["Linh Tran", "Sam Ortiz"])
  }

  @Test @MainActor func keywordsAreSanitisedAndLimitedToFifty() async throws {
    let messy = [
      "  Linh <b>Tran</b>  ", "Sam\nOrtiz", "", "   ", "linh <b>tran</b>", "Dang <>",
    ]
    let crowd = (1...80).map { "Guest \($0)" }
    let event = CalendarEvent.make(
      from: startedAt.addingTimeInterval(-60), attendees: messy + crowd)
    let recorded = try await record(calendar: FakeCalendar([event]))

    let keywords = recorded.input.vocabulary
    #expect(keywords.count == 50)
    #expect(Array(keywords.prefix(3)) == ["Linh bTran/b", "Sam Ortiz", "Dang"])
    #expect(keywords.allSatisfy { !$0.contains("<") && !$0.contains(">") && !$0.contains("\n") })
    #expect(Set(keywords.map { $0.lowercased() }).count == 50)
    #expect(keywords.last == "Guest 47")
  }

  @Test @MainActor func theNoteKeepsEveryAttendeeEvenWhenFewerAreKeywords() async throws {
    let crowd = (1...80).map { "Guest \($0)" }
    let event = CalendarEvent.make(from: startedAt.addingTimeInterval(-60), attendees: crowd)
    let recorded = try await record(calendar: FakeCalendar([event]))

    #expect(recorded.note.calendarEvent?.attendees == crowd)
    #expect(recorded.input.vocabulary == Array(crowd.prefix(50)))
  }

  @Test @MainActor func attendeesReachTheTranscriptionRequestOfTheOpenAIEngine() async throws {
    let transport = StubTransport([
      OpenAIReply.transcription("Linh will send the deck."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    let setup = OpenAISetup(keyStore: InMemoryKeyStore(), transport: transport)
    try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key")
    let event = CalendarEvent.make(
      from: startedAt.addingTimeInterval(-60), attendees: ["Linh Tran", "Sam <Ortiz>"])
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: orNeedsKey { try? setup.engine().map { StagedEngine($0) } },
      destinations: [],
      calendar: { FakeCalendar([event]) }
    )
    let chunks = try Fixture.chunks(count: 2, mode: .memo, startedAt: startedAt)

    for chunk in chunks { try await pipeline.receive(chunk) }

    let request = try #require(await transport.requests.first)
    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    let keywords = body.components(separatedBy: "name=\"keywords[]\"\r\n\r\n").dropFirst()
      .map { $0.components(separatedBy: "\r\n--").first ?? "" }
    #expect(keywords == ["Linh Tran", "Sam Ortiz"])
  }

  // MARK: - Series

  @Test @MainActor func aRecurringEventPutsItsNotesInOneSeries() async throws {
    let weekly = "weekly-design-sync"
    let monday = CalendarEvent.make(
      from: startedAt.addingTimeInterval(-60), seriesID: weekly)
    let nextMonday = CalendarEvent.make(
      from: startedAt.addingTimeInterval(7 * 86_400 - 60), seriesID: weekly)
    let calendar = FakeCalendar([monday, nextMonday])

    let first = try await record(at: 0, calendar: calendar)
    let second = try await record(at: 7 * 86_400, calendar: calendar)

    let series = try allSeries()
    #expect(series.count == 1)
    #expect(first.note.series?.title == "Design sync")
    #expect(first.note.series?.id == second.note.series?.id)
    #expect(series.first?.notes?.count == 2)
  }

  @Test @MainActor func differentRecurringEventsAreDifferentSeries() async throws {
    let first = try await record(
      calendar: FakeCalendar([
        .make("Design sync", from: startedAt.addingTimeInterval(-60), seriesID: "design")
      ]))
    let second = try await record(
      at: 7_200,
      calendar: FakeCalendar([
        .make("Standup", from: startedAt.addingTimeInterval(7_140), seriesID: "standup")
      ]))

    #expect(try allSeries().count == 2)
    #expect(first.note.series?.id != second.note.series?.id)
    #expect(second.note.series?.title == "Standup")
  }

  @Test @MainActor func aOneOffEventHasNoSeries() async throws {
    let event = CalendarEvent.make(from: startedAt.addingTimeInterval(-60), seriesID: nil)
    let recorded = try await record(calendar: FakeCalendar([event]))

    #expect(recorded.note.calendarEvent?.title == "Design sync")
    #expect(recorded.note.series == nil)
    #expect(try allSeries().isEmpty)
  }

  // MARK: - Permission denied

  @Test @MainActor func aNoteIsMadeAsUsualWhenTheCalendarIsOffOrDenied() async throws {
    let off = try await record(calendar: nil)
    let denied = try await record(calendar: FakeCalendar([]))

    for recorded in [off, denied] {
      #expect(recorded.note.status == .ready)
      #expect(recorded.note.title == "Send the deck")
      #expect(recorded.note.calendarEvent == nil)
      #expect(recorded.note.series == nil)
      #expect(recorded.input.vocabulary.isEmpty)
    }
  }

  @Test @MainActor func aWearerWhoDeniesCalendarAccessGetsPlainNotes() async throws {
    let event = CalendarEvent.make(
      from: startedAt.addingTimeInterval(-60), attendees: ["Linh Tran"], seriesID: "weekly")
    let source = FakeCalendar([event], grantsAccess: false)
    let setup = CalendarSetup(
      source: source, settings: CalendarSettings(suiteName: UUID().uuidString))

    let isOn = try await setup.turnOn()
    let recorded = try await record(calendar: setup.activeSource)

    #expect(isOn == false)
    #expect(recorded.note.status == .ready)
    #expect(recorded.note.calendarEvent == nil)
    #expect(recorded.note.series == nil)
    #expect(recorded.input.vocabulary.isEmpty)
    #expect(source.queries.isEmpty)
  }
}

@Suite struct CalendarSetupTests {
  let settings = CalendarSettings(suiteName: UUID().uuidString)

  @Test func allowingAccessTurnsCalendarContextOn() async throws {
    let source = FakeCalendar()
    let setup = CalendarSetup(source: source, settings: settings)
    #expect(setup.activeSource == nil)

    let isOn = try await setup.turnOn()

    #expect(isOn)
    #expect(setup.isOn)
    #expect(settings.isEnabled)
    #expect(setup.activeSource != nil)
  }

  @Test func theWearerCanTurnItOffAndOnAgain() async throws {
    let setup = CalendarSetup(source: FakeCalendar(), settings: settings)
    _ = try await setup.turnOn()

    setup.turnOff()
    #expect(setup.isOn == false)
    #expect(setup.activeSource == nil)
    _ = try await setup.turnOn()

    #expect(setup.activeSource != nil)
  }
}
