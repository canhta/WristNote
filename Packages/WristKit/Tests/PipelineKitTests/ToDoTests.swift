import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// To-dos (#112): the Commitments, Tasks and Asks the Wearer ticks off and
/// adds to Reminders, each once, from every path.
@Suite struct ToDoTests {
  let container: ModelContainer
  let directory: URL
  let store = InMemoryReminderStore()
  let settings = RemindersSettings(suiteName: UUID().uuidString)

  static let utc = TimeZone(identifier: "UTC") ?? .gmt

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  /// A task said with a time of day and urgency, as the Engine drafts it.
  static let deck = DraftItem(
    kind: .task, text: "I need to send Lan the revised deck by 3 pm Thursday.",
    title: "Send Lan the revised deck",
    details: "Lan needs it before Friday's design review; include the pricing slide.",
    wristText: "Send Lan the revised deck", owner: .me,
    due: .weekday(5, weeksAhead: 0), dueTime: SpokenTime(hour: 15, minute: 0),
    priority: .high, confidence: 0.9,
    evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0), quote: "I need to send Lan")

  static let items = [
    deck,
    Fixture.item(.commitment, "Book the room."),
    Fixture.item(.ask, "Minh wants the budget numbers."),
    Fixture.item(.keyPoint, "Launch moves to May."),
  ]

  func pipeline(
    rules: [Rule] = [], templates: TemplateSettings = TemplateSettings(),
    watch: (any WatchDelivery)? = nil
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft(items: Self.items)) },
      destinations: [
        RemindersDestination(
          store: store, settings: settings, calendar: Self.calendar,
          locale: Locale(identifier: "en"))
      ],
      rules: { rules },
      templates: { templates },
      timeZone: { Self.utc },
      watch: watch
    )
  }

  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar
  }()

  /// 2026-12-14: "Thursday" said on a Thursday has no day, so the Recording
  /// cannot be made on whatever day the test runs.
  static let monday = Date(timeIntervalSince1970: 1_797_238_800)

  func readyNote(through pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 1, startedAt: Self.monday)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  /// The Note as stored now, read in a context of its own so nothing read
  /// earlier is cached.
  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try ModelContext(container).fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    ).first
  }

  @Test @MainActor func automaticDeliverySendsCommitmentsAndTasksWithTitleDueTimeAndPriority()
    async throws
  {
    settings.isEnabled = true
    let noteID = try await readyNote(through: pipeline())

    let reminders = store.added.map(\.reminder)
    #expect(reminders.map(\.title) == ["Send Lan the revised deck", "Book the room."])
    #expect(reminders[0].due?.hour == 15)
    #expect(reminders[0].due?.minute == 0)
    #expect(reminders[0].due?.weekday == nil)
    #expect(reminders[0].priority == .high)
    #expect(reminders[0].alarm.map { Self.calendar.component(.hour, from: $0) } == 15)
    #expect(reminders[0].notes.hasPrefix("Lan needs it before Friday's design review"))
    #expect(reminders[0].notes.contains("“I need to send Lan…”"))
    #expect(reminders[1].due == nil)
    let note = try #require(try storedNote(noteID))
    #expect(note.orderedItems.map(\.isInReminders) == [true, true, false, false])
  }

  @Test @MainActor func everyPathAddsEachToDoOnceAndTheWearerCanAddTheAsksLater() async throws {
    settings.isEnabled = true
    let watch = FakeWatch()
    let pipeline = pipeline(rules: [Rule(when: .mode(.memo), sendTo: .reminders)], watch: watch)
    let noteID = try await readyNote(through: pipeline)

    // The Watch, then the notification, ask again.
    try await pipeline.deliver(noteID: noteID, to: .reminders)
    try await pipeline.deliver(noteID: noteID, to: .reminders)
    // The Wearer chooses every to-do on the iPhone, the ones already added
    // too.
    let items = try #require(try storedNote(noteID)).orderedItems
    let outcome = try await pipeline.deliver(
      items.filter(\.kind.isToDo).map(ToDoEdit.init), ofNote: noteID, to: .reminders)

    #expect(outcome == .delivered)
    #expect(
      store.added.map(\.reminder.title) == [
        "Send Lan the revised deck", "Book the room.", "Minh wants the budget numbers.",
      ])
    #expect(watch.results.map(\.outcome) == [.delivered, .delivered])
    #expect(try storedNote(noteID)?.orderedItems.map(\.isInReminders) == [true, true, true, false])
  }

  @Test @MainActor func whatTheWearerEditsIsWhatRemindersGetsAndTheItemKeeps() async throws {
    let noteID = try await readyNote(through: pipeline())
    let friday = try #require(
      Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 8, hour: 9, minute: 30)))
    let book = try #require(try storedNote(noteID)?.orderedItems[1])
    var edit = ToDoEdit(book)
    edit.title = "Book the big room"
    edit.details = "For twelve people."
    edit.due = friday
    edit.dueHasTime = true
    edit.priority = .medium

    let outcome = try await pipeline().deliver([edit], ofNote: noteID, to: .reminders)

    #expect(outcome == .delivered)
    let reminder = try #require(store.added.first?.reminder)
    #expect(store.added.count == 1)
    #expect(reminder.title == "Book the big room")
    #expect(reminder.notes.hasPrefix("For twelve people.\n\n"))
    #expect(reminder.due == DateComponents(year: 2027, month: 1, day: 8, hour: 9, minute: 30))
    #expect(reminder.priority == .medium)
    let stored = try #require(try storedNote(noteID)?.orderedItems[1])
    #expect(stored.title == "Book the big room")
    #expect(stored.due == friday)
    #expect(stored.isInReminders)
  }

  @Test @MainActor func aTemplateChoosesWhichKindsGoToRemindersAutomatically() async throws {
    settings.isEnabled = true
    let asks = Template(
      name: "Asks only", instructions: "", toDoKinds: [.ask, .keyPoint])
    let templates = TemplateSettings(custom: [asks], modeDefaults: [.memo: asks.id])

    let noteID = try await readyNote(through: pipeline(templates: templates))

    #expect(try storedNote(noteID)?.toDoKinds == [.ask])
    #expect(store.added.map(\.reminder.title) == ["Minh wants the budget numbers."])
  }

  @Test @MainActor func aTickIsStoredAndTheWatchShowsIt() async throws {
    let watch = FakeWatch()
    let pipeline = pipeline(watch: watch)
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.markDone(true, item: 1, ofNote: noteID)
    // A key point is not a to-do and cannot be ticked.
    try await pipeline.markDone(true, item: 3, ofNote: noteID)

    #expect(try storedNote(noteID)?.orderedItems.map(\.isDone) == [false, true, false, false])
    let shown = try #require(watch.reports.last)
    #expect(shown.status == .ready)
    #expect(shown.items.map(\.isDone) == [false, true, false, false])

    try await pipeline.markDone(false, item: 1, ofNote: noteID)

    #expect(try storedNote(noteID)?.orderedItems[1].isDone == false)
  }

  @Test @MainActor func aToDoAlreadyDoneIsNotAddedToReminders() async throws {
    let pipeline = pipeline()
    let noteID = try await readyNote(through: pipeline)
    try await pipeline.markDone(true, item: 1, ofNote: noteID)

    try await pipeline.deliver(noteID: noteID, to: .reminders)

    #expect(store.added.map(\.reminder.title) == ["Send Lan the revised deck"])
  }

  @Test @MainActor func aWrongToDoIsRemovedFromTheNoteAndTheWatchButItsReminderStays()
    async throws
  {
    settings.isEnabled = true
    let watch = FakeWatch()
    let pipeline = pipeline(watch: watch)
    let noteID = try await readyNote(through: pipeline)
    #expect(store.added.map(\.reminder.title) == ["Send Lan the revised deck", "Book the room."])

    try await pipeline.deleteToDo(1, ofNote: noteID)
    // A key point is not a to-do and stays.
    try await pipeline.deleteToDo(3, ofNote: noteID)

    let note = try #require(try storedNote(noteID))
    #expect(
      note.orderedItems.map(\.text) == [Self.deck.text, Self.items[2].text, Self.items[3].text])
    #expect(try ModelContext(container).fetchCount(FetchDescriptor<Item>()) == 3)
    #expect(watch.notes.last?.items.map(\.text) == note.orderedItems.map(\.text))
    #expect(store.added.map(\.reminder.title) == ["Send Lan the revised deck", "Book the room."])
  }

  @Test @MainActor func aSpokenTimeOfDayIsKeptWithTheDueDay() async throws {
    let noteID = try await readyNote(through: pipeline())

    let deck = try #require(try storedNote(noteID)?.orderedItems.first)
    let due = try #require(deck.due)
    #expect(deck.dueHasTime)
    #expect(Self.calendar.component(.hour, from: due) == 15)
    #expect(Self.calendar.component(.weekday, from: due) == 5)
    #expect(deck.title == "Send Lan the revised deck")
    #expect(deck.priority == .high)
    let keyPoint = try #require(try storedNote(noteID)?.orderedItems.last)
    #expect(keyPoint.title.isEmpty)
    #expect(keyPoint.dueHasTime == false)
  }
}
