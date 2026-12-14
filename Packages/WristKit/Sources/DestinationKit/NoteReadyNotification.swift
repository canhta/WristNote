import NoteKit
import UserNotifications

/// The notification that says a Note is ready, and the buttons under it. On
/// Apple Watch, Double Tap presses the first button that is not destructive,
/// so the Wearer's choice for Double Tap on a result is the order of the
/// buttons, and Off is no buttons at all.
public enum NoteReadyNotification {
  public static let categoryIdentifier = "noteReady"
  public static let openActionIdentifier = "openNote"
  public static let addToRemindersActionIdentifier = "addToReminders"

  /// The category to register with the notification center. Open runs in the
  /// foreground, on the device where the Wearer pressed it, which on a Watch
  /// is the Watch app; Add to Reminders runs in the background on the iPhone,
  /// where the Reminders Destination lives.
  public static func category(for choice: ResultDoubleTap) -> UNNotificationCategory {
    let open = UNNotificationAction(
      identifier: openActionIdentifier, title: "Open Note", options: [.foreground])
    let reminders = UNNotificationAction(
      identifier: addToRemindersActionIdentifier, title: "Add to Reminders", options: [])
    let actions =
      switch choice {
      case .openNote: [open, reminders]
      case .addToReminders: [reminders, open]
      case .off: [UNNotificationAction]()
      }
    return UNNotificationCategory(
      identifier: categoryIdentifier, actions: actions, intentIdentifiers: [], options: [])
  }
}
