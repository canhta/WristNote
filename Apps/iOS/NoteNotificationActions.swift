import DestinationKit
import Foundation
import UserNotifications

/// Takes the buttons under the "Note ready" notification that run on the
/// iPhone: delivering the Note to a Destination, such as Add to Reminders,
/// pressed on the Watch or by Double Tap.
final class NoteNotificationActions: NSObject, UNUserNotificationCenterDelegate {
  private let reception: ChunkReception?

  @MainActor
  init(reception: ChunkReception?) {
    self.reception = reception
    super.init()
    UNUserNotificationCenter.current().delegate = self
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard
      let destination = NoteReadyNotification.destination(
        ofAction: response.actionIdentifier),
      let text = response.notification.request.content.userInfo["noteID"] as? String,
      let noteID = UUID(uuidString: text)
    else { return }
    await reception?.deliver(noteID: noteID, to: destination)
  }
}
