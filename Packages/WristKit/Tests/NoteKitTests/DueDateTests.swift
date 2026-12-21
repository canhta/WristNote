import Foundation
import Testing

@testable import NoteKit

/// Overdue, as Reminders shows it in red: a time passes at that time, a day
/// alone once the day is over, and a done to-do is never overdue.
@Suite struct DueDateTests {
  let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt
    return calendar
  }()

  func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))
      ?? .distantPast
  }

  func toDo(due: Date?, hasTime: Bool, isDone: Bool = false) -> ItemContent {
    ItemContent(
      kind: .commitment, text: "Send the deck", wristText: "Send the deck", owner: .me,
      due: due, dueHasTime: hasTime, confidence: 1,
      evidence: Evidence(segmentIDs: [], timestampMilliseconds: 0), isDone: isDone)
  }

  @Test func aDayAloneIsOverdueOnlyOnceTheDayIsOver() {
    let due = date(20, 0)
    #expect(!toDo(due: due, hasTime: false).isOverdue(now: date(20, 23, 59), calendar: calendar))
    #expect(toDo(due: due, hasTime: false).isOverdue(now: date(21, 0, 1), calendar: calendar))
  }

  @Test func aTimeIsOverdueOnceItPasses() {
    let due = date(21, 15)
    #expect(!toDo(due: due, hasTime: true).isOverdue(now: date(21, 14, 59), calendar: calendar))
    #expect(toDo(due: due, hasTime: true).isOverdue(now: date(21, 15, 1), calendar: calendar))
  }

  @Test func aDoneOrUndatedToDoIsNeverOverdue() {
    #expect(
      !toDo(due: date(1, 9), hasTime: true, isDone: true).isOverdue(
        now: date(21, 9), calendar: calendar))
    #expect(!toDo(due: nil, hasTime: false).isOverdue(now: date(21, 9), calendar: calendar))
  }
}
