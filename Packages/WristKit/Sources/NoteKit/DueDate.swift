import Foundation

/// When a to-do's due date has passed, as Reminders shows it: a time said or
/// set passes at that time; a day alone passes once the day is over.
public enum DueDate {
  /// Whether `due` has passed at `now`.
  public static func isPast(
    _ due: Date, hasTime: Bool, now: Date, calendar: Calendar = .current
  ) -> Bool {
    hasTime ? due < now : due < calendar.startOfDay(for: now)
  }
}

extension ItemContent {
  /// Whether this Item is overdue: it has a due date that has passed and is
  /// not done.
  public func isOverdue(now: Date, calendar: Calendar = .current) -> Bool {
    guard let due, !isDone else { return false }
    return DueDate.isPast(due, hasTime: dueHasTime, now: now, calendar: calendar)
  }
}
