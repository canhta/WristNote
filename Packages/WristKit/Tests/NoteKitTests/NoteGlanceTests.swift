import Foundation
import SwiftData
import Testing

@testable import NoteKit

/// What the iPhone shows once instead of twice, and the order it shows to-dos
/// in: on the home's Up Next and in a Note's To-dos.
@Suite struct NoteGlanceTests {
  // MARK: Restatement

  @Test func aOneLinerThatRewordsTheTitleRepeatsIt() {
    #expect(
      Restatement.repeats(
        "Send Lan the revised deck before the design review.", "Revised deck for Lan"))
    #expect(
      Restatement.repeats(
        "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế.",
        "Bản trình bày đã sửa cho Lan"))
    #expect(Restatement.repeats("Standup", "Standup"))
    #expect(Restatement.repeats("", "Groceries"))
    // Shorter than the title and holding nothing new.
    #expect(Restatement.repeats("Revised deck", "Send Lan the revised deck before review"))
  }

  @Test func aOneLinerThatSaysMoreThanTheTitleIsShown() {
    #expect(!Restatement.repeats("Minh needs the Q1 budget numbers by Thursday.", "Standup"))
    #expect(!Restatement.repeats("Buy rice, eggs and coffee.", "Groceries"))
    #expect(
      !Restatement.repeats(
        "Minh needs the Q1 budget by Friday, and the team agreed to cut travel next quarter.",
        "Q1 budget"))
    #expect(
      !Restatement.repeats(
        "Launch moves to May; pricing slide still open.", "Pricing slide decision"))
    #expect(!Restatement.repeats("Launch moves to May.", ""))
  }

  @Test func aSummaryThatOnlyStatesTheFirstToDoRepeatsIt() {
    #expect(
      Restatement.repeats(
        "Send Lan the revised deck before the design review.", "Send Lan the revised deck"))
  }

  @Test func aSectionThatSaysAgainAClauseOfTheOneLinerRepeatsIt() {
    let oneLiner = "Launch moves to May; pricing slide still open."
    #expect(Restatement.repeatsAnyClause("The pricing slide is still open.", of: oneLiner))
    #expect(Restatement.repeatsAnyClause("Launch moves to May.", of: oneLiner))
    #expect(
      !Restatement.repeatsAnyClause("The budget for Q2 is cut by ten percent.", of: oneLiner))
  }

  // MARK: To-do order

  let container: ModelContainer
  let context: ModelContext
  static let start = Date(timeIntervalSince1970: 1_797_000_000)

  init() throws {
    container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    context = ModelContext(container)
  }

  func note(daysAgo: Int, status: NoteStatus = .ready, _ items: [ItemContent]) -> Note {
    let note = Note(
      id: UUID(), recordedAt: Self.start.addingTimeInterval(Double(-daysAgo) * 86_400))
    context.insert(note)
    note.status = status
    note.items = items.enumerated().map { position, content in
      let item = Item(position: position, content: content)
      context.insert(item)
      return item
    }
    return note
  }

  func toDo(
    _ title: String, _ kind: ItemKind = .task, dueInDays: Int? = nil,
    priority: ItemPriority? = nil, done: Bool = false
  ) -> ItemContent {
    ItemContent(
      kind: kind, text: title, title: title, wristText: title, owner: .me,
      due: dueInDays.map { Self.start.addingTimeInterval(Double($0) * 86_400) },
      priority: priority, confidence: 0.9,
      evidence: Evidence(segmentIDs: [], timestampMilliseconds: 0), quote: "", isDone: done)
  }

  @Test func aNotesToDosGoOpenFirstThenSoonestDueThenHighestPriority() {
    let note = note(
      daysAgo: 0,
      [
        toDo("undated low", priority: .low),
        toDo("done soon", dueInDays: 1, done: true),
        toDo("in three days", .commitment, dueInDays: 3),
        toDo("key point", .keyPoint),
        toDo("undated high", .ask, priority: .high),
        toDo("tomorrow", dueInDays: 1),
        toDo("undated plain"),
      ])

    #expect(
      ToDoOrder.sorted(note.orderedItems).map(\.title) == [
        "tomorrow", "in three days", "undated high", "undated low", "undated plain", "done soon",
      ])
  }

  @Test func addToRemindersChoosesOpenToDosOfTheNotesKindsOnly() {
    let note = note(
      daysAgo: 0,
      [
        toDo("open task"),
        toDo("done commitment", .commitment, done: true),
        toDo("open ask", .ask),
        toDo("key point", .keyPoint),
      ])

    #expect(
      note.orderedItems.filter(note.choosesForReminders).map(\.title) == ["open task"])
  }

  @Test func upNextTakesTheFirstOpenToDosAcrossReadyNotes() {
    _ = note(daysAgo: 2, [toDo("old high", priority: .high), toDo("old due", dueInDays: 5)])
    _ = note(
      daysAgo: 0, [toDo("new high", priority: .high), toDo("done", dueInDays: 0, done: true)])
    _ = note(daysAgo: 0, status: .failed, [toDo("failed due", dueInDays: 0)])
    _ = note(daysAgo: 1, [toDo("overdue", dueInDays: -1), toDo("plain")])
    let notes = (try? context.fetch(FetchDescriptor<Note>())) ?? []

    #expect(
      ToDoOrder.upNext(in: notes).map(\.title) == ["overdue", "old due", "new high"])
    #expect(ToDoOrder.upNext(in: notes, count: 5).map(\.title).last == "plain")
  }

  @Test func aToDoTickedOnUpNextKeepsItsPlaceUntilItLeaves() {
    _ = note(daysAgo: 0, [toDo("first", dueInDays: 1), toDo("second", dueInDays: 2)])
    _ = note(daysAgo: 1, [toDo("third", dueInDays: 3), toDo("fourth", dueInDays: 4)])
    let notes = (try? context.fetch(FetchDescriptor<Note>())) ?? []
    let first = ToDoOrder.upNext(in: notes)[0]
    first.isDone = true

    #expect(
      ToDoOrder.upNext(in: notes, keeping: [first.persistentModelID]).map(\.title) == [
        "first", "second", "third",
      ])
    #expect(ToDoOrder.upNext(in: notes).map(\.title) == ["second", "third", "fourth"])
  }

  // MARK: Nothing heard

  @Test func aReadyNoteWithNoItemsAndNoWordsHeardNothing() {
    let silent = note(daysAgo: 0, [])
    silent.segments = [Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 6_000, text: " ")]
    let spoken = note(daysAgo: 0, [])
    spoken.segments = [
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 2_000, text: "Buy rice.")
    ]
    let hesitating = note(daysAgo: 0, [])
    hesitating.segments = [
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 2_000, text: "Um, never mind.")
    ]
    let toDoOnly = note(daysAgo: 0, [toDo("call Minh")])
    let waiting = note(daysAgo: 0, status: .queued, [])

    #expect(silent.heardNothing)
    #expect(!spoken.heardNothing)
    #expect(!hesitating.heardNothing)
    #expect(!toDoOnly.heardNothing)
    #expect(!waiting.heardNothing)
  }
}
