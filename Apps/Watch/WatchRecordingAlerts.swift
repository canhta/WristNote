import CaptureKit
import Foundation
import NoteKit
import UserNotifications
import os

/// Tells the Wearer what happened to a Recording they may not be looking at:
/// a haptic, and a local notification where they must act or should know.
/// The `RecordingSession` follows the same alerts on screen.
struct WatchRecordingAlerts: RecordingAlerts {
  private let logger = Logger(category: "RecordingAlerts")

  func raise(_ alert: RecordingAlert) {
    switch alert {
    case .interrupted(let noteID):
      RecordingHaptic.interruption.play()
      post(
        id: noteID, title: String(localized: "Recording interrupted"),
        body: String(localized: "Tap to resume within 15 minutes."))
    case .resumed(let noteID):
      RecordingHaptic.start.play()
      remove(id: noteID)
    case .notSaving(let noteID):
      RecordingHaptic.interruption.play()
      post(
        id: noteID, title: String(localized: "Recording isn’t saving"),
        body: String(localized: "Free up storage on your Apple Watch."))
    case .savingAgain(let noteID):
      RecordingHaptic.start.play()
      remove(id: noteID)
    case .endedMissingAudio(let noteID), .savedAfterWaiting(let noteID, _):
      remove(id: noteID)
    case .waitingToSave:
      break
    case .endedPartial(let noteID):
      RecordingHaptic.stop.play()
      remove(id: noteID)
      post(
        id: noteID, title: String(localized: "Recording saved"),
        body: String(localized: "Interrupted too long. The Note is partial."))
    case .endedOnLowBattery(let noteID):
      RecordingHaptic.stop.play()
      post(
        id: noteID, title: String(localized: "Recording saved"),
        body: String(localized: "Stopped: battery low."))
    }
  }

  func requestAuthorization() async {
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
    } catch {
      logger.error("Notification authorization failed: \(error)")
    }
  }

  private func post(id noteID: UUID, title: String, body: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let request = UNNotificationRequest(
      identifier: noteID.uuidString, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { error in
      if let error {
        Logger(category: "RecordingAlerts").error(
          "Notification was not posted: \(error)")
      }
    }
  }

  private func remove(id noteID: UUID) {
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [
      noteID.uuidString
    ])
  }
}
