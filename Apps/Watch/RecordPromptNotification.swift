import Foundation
import NoteKit
import TransferKit
import UserNotifications
import os

/// The notification the iPhone's record shortcut raises on the Watch. A tap
/// opens the Watch app and starts the Recording, so the Wearer is recording
/// without finding the app first.
enum RecordPromptNotification {
  static let identifier = "recordPrompt"
  static let modeKey = "startMode"

  static func post(_ prompt: RecordPrompt) {
    let content = UNMutableNotificationContent()
    content.title = prompt.eventTitle.isEmpty ? String(localized: "Record") : prompt.eventTitle
    content.body = String(localized: "Tap to start recording.")
    content.sound = .default
    content.userInfo = [modeKey: prompt.mode.rawValue]
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { error in
      if let error {
        Logger(category: "RecordPrompt").error(
          "Notification was not posted: \(error)")
      }
    }
  }

  /// The Recording a tapped notification asks for; nil for any other notification.
  static func command(in userInfo: [AnyHashable: Any]) -> RecordingCommand? {
    guard let name = userInfo[modeKey] as? String, let mode = Mode(rawValue: name) else {
      return nil
    }
    return .start(mode)
  }
}
