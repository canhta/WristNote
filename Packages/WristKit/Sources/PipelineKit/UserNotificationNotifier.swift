#if os(iOS)
  import DestinationKit
  import Foundation
  import UserNotifications
  import os

  /// `NoteNotifier` over the iPhone's notification center. A notification
  /// posted on the iPhone mirrors to the Watch when the iPhone is locked.
  public struct UserNotificationNotifier: NoteNotifier {
    private let logger = Logger(category: "Notifications")

    public init() {}

    public func post(_ notification: NoteNotificationContent) async {
      do {
        try await UNUserNotificationCenter.current().add(notification.request)
      } catch {
        logger.error(
          "Notification for note \(notification.noteID, privacy: .public) failed: \(error)")
      }
    }

    public func remove(_ identifiers: [String]) async {
      let center = UNUserNotificationCenter.current()
      center.removeDeliveredNotifications(withIdentifiers: identifiers)
      center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
  }
#endif
