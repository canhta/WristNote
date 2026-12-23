import Foundation
import TransferKit
import UserNotifications

/// Takes the Wearer's tap on the notification that offers a Recording, and the
/// tap on a Note's notification, which opens the Note. Its buttons, such as
/// Add to Reminders and Retry, run on the iPhone and never reach this Watch.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
  private let notes: WatchNotes

  @MainActor
  init(notes: WatchNotes) {
    self.notes = notes
    super.init()
    UNUserNotificationCenter.current().delegate = self
  }

  /// Finishes on the main actor: the system takes its snapshot of the app
  /// inside `completionHandler`, which the `async` form of this method calls
  /// on another thread.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping @Sendable () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    let isTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
    let command = isTap ? RecordPromptNotification.command(in: userInfo) : nil
    let noteID = isTap ? (userInfo["noteID"] as? String).flatMap(UUID.init) : nil
    let notes = notes
    Task { @MainActor in
      if let command {
        RecordingCommands.submit(command)
      } else if let noteID {
        notes.openRequest = noteID
      }
      completionHandler()
    }
  }
}
