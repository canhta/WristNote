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

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    let action = response.actionIdentifier
    if action == UNNotificationDefaultActionIdentifier,
      let command = RecordPromptNotification.command(
        in: response.notification.request.content.userInfo)
    {
      RecordingCommands.submit(command)
      return
    }
    guard action == UNNotificationDefaultActionIdentifier,
      let text = response.notification.request.content.userInfo["noteID"] as? String,
      let noteID = UUID(uuidString: text)
    else { return }
    let notes = notes
    await MainActor.run { notes.openRequest = noteID }
  }
}
