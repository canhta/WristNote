import Foundation

/// One reminder to create.
public struct ReminderDraft: Hashable, Sendable {
  public let title: String
  /// The day it is due, without a time of day; nil when it has no due date.
  public let due: DateComponents?
  /// The link back to the Note.
  public let link: URL?
  public let notes: String

  public init(title: String, due: DateComponents?, link: URL?, notes: String) {
    self.title = title
    self.due = due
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
