import EngineKit
import Observation
import UserNotifications
import os

/// Whether the OpenAI Engine is set up, and the Wearer's actions on it. The
/// key goes straight from the text field into the Keychain and is never read
/// back for display.
@MainActor @Observable
final class EngineSetupModel {
  private(set) var isReady = false
  private(set) var problem: String?

  @ObservationIgnored private let setup: OpenAISetup
  @ObservationIgnored private let engineBecameReady: @Sendable () async -> Void
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "EngineSetup")

  init(setup: OpenAISetup, engineBecameReady: @escaping @Sendable () async -> Void) {
    self.setup = setup
    self.engineBecameReady = engineBecameReady
    do {
      isReady = try setup.isReady()
    } catch {
      logger.error("Reading the Engine setup failed: \(error)")
    }
  }

  /// Records that the Wearer accepted the disclosure and saves their key,
  /// then processes Notes that were waiting for it.
  func accept(key: String) async {
    do {
      try setup.accept(OpenAIDisclosure.current, key: key)
    } catch OpenAISetup.SetupError.emptyKey {
      problem = "Paste your OpenAI API key."
      return
    } catch {
      logger.error("Saving the key failed: \(error)")
      problem = "The key couldn't be saved in the Keychain."
      return
    }
    problem = nil
    isReady = true
    await requestNotifications()
    await engineBecameReady()
  }

  func removeKey() {
    do {
      try setup.reset()
      isReady = false
    } catch {
      logger.error("Removing the key failed: \(error)")
      problem = "The key couldn't be removed from the Keychain."
    }
  }

  /// A ready Note is announced by a notification that mirrors to the Watch.
  private func requestNotifications() async {
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
    } catch {
      logger.error("Notification authorization failed: \(error)")
    }
  }
}
