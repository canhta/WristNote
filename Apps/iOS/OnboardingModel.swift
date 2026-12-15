import NoteKit
import Observation
import UserNotifications
import os

/// Where the Wearer is in onboarding, and the one permission it asks for on
/// the iPhone. The microphone is asked on the Watch, where Recordings start.
@MainActor @Observable
final class OnboardingModel {
  private var onboarding = Onboarding()
  private let logger = Logger(category: "Onboarding")

  var step: Onboarding.Step? { onboarding.step }
  var isFinished: Bool { onboarding.isFinished }

  func advance() { onboarding.advance() }

  /// A ready Note is announced by a notification that mirrors to the Watch.
  func allowNotifications() async {
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
    } catch {
      logger.error("Notification authorization failed: \(error)")
    }
  }
}
