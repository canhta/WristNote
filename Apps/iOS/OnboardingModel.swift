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

  func canAdvance(engineReady: Bool) -> Bool {
    onboarding.canAdvance(stepDone: step == .engine && engineReady)
  }

  /// Moves on. A step whose Continue asks for a permission shows the system
  /// alert first, whatever the Wearer answers.
  func advance() async {
    if step?.asksPermissionOnContinue == true { await allowNotifications() }
    onboarding.advance()
  }

  func prompt(engineReady: Bool, hasQueuedNotes: Bool) -> Onboarding.Prompt? {
    onboarding.prompt(engineReady: engineReady, hasQueuedNotes: hasQueuedNotes)
  }

  /// A ready Note is announced by a notification that mirrors to the Watch.
  private func allowNotifications() async {
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
    } catch {
      logger.error("Notification authorization failed: \(error)")
    }
  }
}
