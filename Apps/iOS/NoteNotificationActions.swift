import DestinationKit
import Foundation
import NoteKit
import UIKit
import UserNotifications

/// Takes what the Wearer does with a Note's notification on the iPhone, or
/// on the Watch for a button that runs here: a tap or Add Key opens the
/// Note, where its problem shows in context; a deliver button, such as Add
/// to Reminders or Try Again, delivers it; Retry makes the Note again.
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
    guard let text = response.notification.request.content.userInfo["noteID"] as? String,
      let noteID = UUID(uuidString: text)
    else { return }
    let action = response.actionIdentifier
    if let destination = NoteNotification.destination(ofAction: action) {
      await reception?.deliver(noteID: noteID, to: destination)
    } else if action == NoteNotification.retryActionIdentifier {
      await reception?.retry(noteID: noteID)
    } else if action == UNNotificationDefaultActionIdentifier
      || action == NoteNotification.addKeyActionIdentifier
    {
      // The note list opens a Note link; the app is in the foreground now.
      guard let link = NoteLink.url(for: noteID) else { return }
      await MainActor.run { UIApplication.shared.open(link) }
    }
  }
}
