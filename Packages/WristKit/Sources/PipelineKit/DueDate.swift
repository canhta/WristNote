import EngineKit
import Foundation

extension SpokenDate {
  /// The start of the day this means, counted from the day the Recording
  /// was made where it was made; `nil` when the day is unclear or does not
  /// exist. Eval scores due dates through this same resolution.
  public func resolved(recordedAt: Date, timeZone: TimeZone) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let recordingDay = calendar.startOfDay(for: recordedAt)
    switch self {
    case .ambiguous:
      return nil
    case .daysAfterRecording(let days):
      guard days >= 0 else { return nil }
      return calendar.date(byAdding: .day, value: days, to: recordingDay)
    case .weekday(let weekday, let weeksAhead):
      guard (1...7).contains(weekday), weeksAhead >= 0 else { return nil }
      let today = calendar.component(.weekday, from: recordingDay)
      // "Wednesday" said on a Wednesday could mean today or next week.
      guard weekday != today || weeksAhead > 0 else { return nil }
      let days = (weekday - today + 7) % 7 + 7 * weeksAhead
      return calendar.date(byAdding: .day, value: days, to: recordingDay)
    case .date(let year, let month, let day):
      if let year {
        return Self.day(year: year, month: month, day: day, in: calendar)
      }
      let thisYear = calendar.component(.year, from: recordingDay)
      // A day this year does not have, such as February 30, is unclear.
      guard let candidate = Self.day(year: thisYear, month: month, day: day, in: calendar)
      else { return nil }
      if candidate >= recordingDay { return candidate }
      return Self.day(year: thisYear + 1, month: month, day: day, in: calendar)
    }
  }

  private static func day(year: Int, month: Int, day: Int, in calendar: Calendar) -> Date? {
    let components = DateComponents(year: year, month: month, day: day)
    guard components.isValidDate(in: calendar) else { return nil }
    return calendar.date(from: components)
  }
}

extension SpokenTime {
  /// This time of day on `day` where the Recording was made; nil for a time
  /// the day does not have.
  public func on(_ day: Date, timeZone: TimeZone) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
  }
}
