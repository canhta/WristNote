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

  #if DEBUG
    /// `-onboardingStep <1|2>` opens onboarding on its second or third page,
    /// for screenshots.
    init() {
      let arguments = ProcessInfo.processInfo.arguments
      guard let flag = arguments.firstIndex(of: "-onboardingStep"),
        arguments.indices.contains(flag + 1), let skipped = Int(arguments[flag + 1])
      else { return }
      for _ in 0..<min(skipped, Onboarding.Step.allCases.count - 1) { onboarding.advance() }
    }
  #endif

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
