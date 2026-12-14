import DestinationKit
import Foundation
import UserNotifications

/// Takes the Wearer's tap on the notification that offers a Recording, and the
/// tap, or Double Tap, on the notification that says a Note is ready. The
/// system runs the Open action on the Watch, so it lands here.
/// Add to Reminders runs on the iPhone and never reaches this Watch.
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
    guard
      action == UNNotificationDefaultActionIdentifier
        || action == NoteReadyNotification.openActionIdentifier,
      let text = response.notification.request.content.userInfo["noteID"] as? String,
      let noteID = UUID(uuidString: text)
    else { return }
    let notes = notes
    await MainActor.run { notes.openRequest = noteID }
  }
}
