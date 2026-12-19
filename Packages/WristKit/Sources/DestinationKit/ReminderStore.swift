import Foundation
import NoteKit

/// One reminder to create.
public struct ReminderDraft: Hashable, Sendable {
  public let title: String
  /// The day it is due, with the hour and minute when a time was said (with
  /// none it is an all-day reminder); nil when it has no due date.
  public let due: DateComponents?
  public let priority: ItemPriority?
  /// When the reminder alerts: the time said with the due date; nil for a
  /// day without a time, which Reminders alerts at its Today Notification
  /// time.
  public let alarm: Date?
  /// The link back to the Note.
  public let link: URL?
  public let notes: String

  public init(
    title: String, due: DateComponents?, priority: ItemPriority? = nil, alarm: Date? = nil,
    link: URL?, notes: String
  ) {
    self.title = title
    self.due = due
    self.priority = priority
    self.alarm = alarm
    self.link = link
    self.notes = notes
  }
}

/// A list in the Reminders app.
public struct ReminderList: Hashable, Identifiable, Sendable {
  public let id: String
  public let title: String

  public init(id: String, title: String) {
    self.id = id
    self.title = title
  }
}

/// The Reminders app as the Reminders Destination uses it: EventKit on a
/// device, a fake under test.
public protocol ReminderStore: Sendable {
  /// Asks the Wearer for access to Reminders (a one-time prompt) and says
  /// whether it is granted.
  func requestAccess() async throws -> Bool
  func lists() async -> [ReminderList]
  /// Adds reminders to the list with the given ID, or the Wearer's default
  /// list when `listID` is nil or no longer exists.
  func add(_ reminders: [ReminderDraft], toList listID: String?) async throws
}
