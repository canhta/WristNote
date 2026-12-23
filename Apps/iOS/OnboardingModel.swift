import EngineKit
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
    /// Opens on a later page, for screenshots.
    init() {
      let skipped = min(
        DebugLaunch.current.skippedOnboardingSteps, Onboarding.Step.allCases.count - 1)
      for _ in 0..<skipped { onboarding.advance() }
    }
  #endif

  var step: Onboarding.Step? { onboarding.step }
  var isFinished: Bool { onboarding.isFinished }

  var isOnLastStep: Bool { onboarding.isOnLastStep }

  /// Moves on. A step whose Continue asks for a permission shows the system
  /// alert first, whatever the Wearer answers.
  func advance() async {
    if step?.asksPermissionOnContinue == true { await allowNotifications() }
    onboarding.advance()
  }

  func asksForSetup(of block: EngineSelection.Block?, mayAsk: Bool) -> Bool {
    onboarding.asksForSetup(of: block?.problemName, mayAsk: mayAsk)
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

extension EngineSelection.Block {
  /// What the Wearer was asked about is remembered by; one name whatever
  /// keeps Apple Intelligence from running.
  fileprivate var problemName: String {
    switch self {
    case .openAIKeyNeeded: "openAIKeyNeeded"
    case .openAIAgreementNeeded: "openAIAgreementNeeded"
    case .openAIKeyUnreadable: "openAIKeyUnreadable"
    case .appleIntelligenceUnavailable: "appleIntelligenceUnavailable"
    case .onDeviceTranscriptionUnavailable: "onDeviceTranscriptionUnavailable"
    }
  }
}
