import Foundation
import NoteKit

/// One event on the Wearer's calendars.
public struct CalendarEvent: Hashable, Sendable {
  public let title: String
  public let start: Date
  public let end: Date
  public let isAllDay: Bool
  /// The names of everyone invited besides the Wearer.
  public let attendees: [String]
  /// What every occurrence of a recurring event shares; nil for an event that
  /// happens once.
  public let seriesID: String?

  public init(
    title: String, start: Date, end: Date, isAllDay: Bool, attendees: [String], seriesID: String?
  ) {
    self.title = title
    self.start = start
    self.end = end
    self.isAllDay = isAllDay
    self.attendees = attendees
    self.seriesID = seriesID
  }
}

/// The Wearer's calendars as the pipeline reads them: EventKit on a device,
/// a fake under test. Calendar access is optional, so a source with no
/// access simply has no events.
public protocol CalendarSource: Sendable {
  /// Asks the Wearer for access to their calendars (a one-time prompt) and
  /// says whether it is granted.
  func requestAccess() async throws -> Bool
  /// The events that overlap the time span; empty without access.
  func events(from start: Date, to end: Date) async -> [CalendarEvent]
}

extension CalendarEvent {
  /// The event a Recording that ran `interval` was made during: of the timed
  /// events that overlap it, the one overlapping longest, the earlier one on
  /// a tie. A Recording that is only an instant counts an event holding it.
  static func overlapping(_ interval: DateInterval, in events: [CalendarEvent]) -> CalendarEvent? {
    func overlap(_ event: CalendarEvent) -> TimeInterval? {
      guard !event.isAllDay, event.end > event.start else { return nil }
      if interval.duration == 0 {
        return event.start <= interval.start && interval.start < event.end ? 0 : nil
      }
      let length = min(event.end, interval.end).timeIntervalSince(max(event.start, interval.start))
      return length > 0 ? length : nil
    }
    return events.compactMap { event in overlap(event).map { (event, $0) } }
      .min { ($1.1, $0.0.start) < ($0.1, $1.0.start) }?.0
  }

  /// What a Note keeps of the event: attendees as the Wearer would read
  /// them, each once.
  var context: CalendarContext {
    var seen = Set<String>()
    let names = attendees.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0).inserted }
    return CalendarContext(title: title, attendees: names)
  }
}
