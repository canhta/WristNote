import EngineKit
import Foundation
import NoteKit
import Observation
import os

/// Which Engine makes the Wearer's Notes, and the Wearer's actions on the
/// OpenAI key. The key goes straight from the text field into the Keychain
/// and is never read back for display.
@MainActor @Observable
final class EngineSetupModel {
  /// Whether an Engine can make Notes: Apple Intelligence, or OpenAI with a
  /// saved key.
  private(set) var isReady = false
  /// Whether the Wearer saved an OpenAI key, which opts into OpenAI.
  private(set) var hasOpenAIKey = false
  /// Whether this iPhone can make Notes with Apple Intelligence.
  private(set) var isAppleIntelligenceAvailable = false
  private(set) var problem: LocalizedStringResource?

  @ObservationIgnored private let setup: OpenAISetup
  @ObservationIgnored private let selection: EngineSelection
  @ObservationIgnored private let appleIntelligence: @Sendable () -> AppleIntelligence
  @ObservationIgnored private let engineBecameReady: @Sendable () async -> Void
  private let logger = Logger(category: "EngineSetup")

  init(
    setup: OpenAISetup, appleIntelligence: @escaping @Sendable () -> AppleIntelligence,
    engineBecameReady: @escaping @Sendable () async -> Void
  ) {
    self.setup = setup
    self.selection = EngineSelection(openAI: setup, appleIntelligence: appleIntelligence)
    self.appleIntelligence = appleIntelligence
    self.engineBecameReady = engineBecameReady
    read()
  }

  /// Reads the choice again, as Apple Intelligence can become ready (its
  /// model finished downloading) while the app runs, and processes the Notes
  /// that waited when an Engine became ready.
  func refresh() async {
    let wasReady = isReady
    read()
    if isReady && !wasReady { await engineBecameReady() }
  }

  /// Records that the Wearer accepted the disclosure and saves their key,
  /// then processes Notes that were waiting for it.
  func accept(key: String) async {
    do {
      try setup.accept(OpenAIDisclosure.current(), key: key)
    } catch OpenAISetup.SetupError.emptyKey {
      problem = LocalizedStringResource("Paste your OpenAI API key.")
      return
    } catch {
      logger.error("Saving the key failed: \(error)")
      problem = LocalizedStringResource("The key couldn't be saved in the Keychain.")
      return
    }
    problem = nil
    read()
    await engineBecameReady()
  }

  func removeKey() {
    do {
      try setup.reset()
      read()
    } catch {
      logger.error("Removing the key failed: \(error)")
      problem = LocalizedStringResource("The key couldn't be removed from the Keychain.")
    }
  }

  private func read() {
    isAppleIntelligenceAvailable = appleIntelligence() == .available
    do {
      hasOpenAIKey = try setup.isReady()
      switch try selection.choice() {
      case .apple, .openAI: isReady = true
      case .openAIKeyNeeded(let reason):
        isReady = false
        logger.info(
          "Apple Intelligence is unavailable: \(String(describing: reason), privacy: .public)")
      }
    } catch {
      logger.error("Reading the Engine setup failed: \(error)")
    }
  }
}
