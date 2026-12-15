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

  /// The Wearer has answered the notification request, whatever the answer.
  private(set) var notificationsAsked = false

  var step: Onboarding.Step? { onboarding.step }
  var isFinished: Bool { onboarding.isFinished }

  func canAdvance(engineReady: Bool) -> Bool {
    let done =
      switch step {
      case .permissions: notificationsAsked
      case .engine: engineReady
      case .calendarAndReminders, nil: true
      }
    return onboarding.canAdvance(stepDone: done)
  }

  func advance() { onboarding.advance() }

  func prompt(engineReady: Bool, hasQueuedNotes: Bool) -> Onboarding.Prompt? {
    onboarding.prompt(engineReady: engineReady, hasQueuedNotes: hasQueuedNotes)
  }

  /// A ready Note is announced by a notification that mirrors to the Watch.
  func allowNotifications() async {
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
    } catch {
      logger.error("Notification authorization failed: \(error)")
    }
    notificationsAsked = true
  }
}
