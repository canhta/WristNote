import EngineKit
import Foundation
import NoteKit
import Observation
import os

/// Where each stage of making a Note runs (ADR-0004), and the Wearer's
/// actions on the OpenAI key. The key goes straight from the text field into
/// the Keychain and is never read back for display.
@MainActor @Observable
final class EngineSetupModel {
  /// The Wearer's choice for each stage. Changing it is stored at once, and
  /// Notes that waited are made when it lets a stage run.
  var settings: EngineSettings {
    didSet {
      guard settings != oldValue else { return }
      do {
        try settings.store()
      } catch {
        logger.error("Storing the Engine settings failed: \(error)")
      }
      refresh()
    }
  }
  /// Whether both stages can run: Notes are made.
  private(set) var isReady = false
  /// Why a stage cannot run, while one cannot.
  private(set) var block: EngineSelection.Block?
  /// Whether the Wearer saved an OpenAI key.
  private(set) var hasOpenAIKey = false
  /// Whether the saved key was accepted under an older disclosure: the
  /// Wearer agrees to the current one and keeps the key.
  private(set) var needsAgreement = false
  /// Whether the Keychain refused to say if a key is saved. Nothing is known
  /// to run, so Notes wait and Settings says so, until a read succeeds.
  private(set) var cannotReadKey = false
  /// Whether Apple Intelligence can write Notes on this iPhone now.
  private(set) var isAppleIntelligenceAvailable = false
  /// Whether this iPhone transcribes on device.
  private(set) var canTranscribeOnDevice = false
  private(set) var problem: LocalizedStringResource?
  /// The Engines that write Notes on this iPhone, in the order they are
  /// tried (EngineSelection); empty while writing cannot run.
  private(set) var writers: [EngineName] = []

  @ObservationIgnored private let setup: OpenAISetup
  @ObservationIgnored private let keyCheck: OpenAIKeyCheck
  @ObservationIgnored private let selection: EngineSelection
  @ObservationIgnored private let apple: @Sendable () -> AppleCapabilities
  /// Starts the Notes that waited, in work the app owns: nothing here waits
  /// for them.
  @ObservationIgnored private let engineBecameReady: @MainActor () -> Void
  private let logger = Logger(category: "EngineSetup")

  init(
    setup: OpenAISetup, keyCheck: OpenAIKeyCheck, selection: EngineSelection,
    apple: @escaping @Sendable () -> AppleCapabilities,
    engineBecameReady: @escaping @MainActor () -> Void
  ) {
    self.setup = setup
    self.keyCheck = keyCheck
    self.selection = selection
    self.apple = apple
    self.engineBecameReady = engineBecameReady
    settings = .stored()
    read()
  }

  /// Reads the plans again, as Apple Intelligence can become ready (its
  /// model finished downloading) while the app runs, and starts the Notes
  /// that waited when both stages became able to run.
  func refresh() {
    let wasReady = isReady
    read()
    if isReady && !wasReady { engineBecameReady() }
  }

  /// Asks OpenAI about the key, then records that the Wearer accepted the
  /// disclosure and saves the key, and starts the Notes that were waiting for
  /// it without waiting for them. A key OpenAI refuses is not saved; one it
  /// could not be asked about is, and Recordings wait for it as for any key.
  /// Returns whether the key was saved; when not, `problem` says why.
  func accept(key: String) async -> Bool {
    guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      problem = LocalizedStringResource("Paste your OpenAI key.")
      return false
    }
    if await keyCheck.check(key) == .refused {
      logger.info("OpenAI refused the key; not saved")
      problem = LocalizedStringResource("OpenAI refused this key.")
      return false
    }
    do {
      try setup.accept(OpenAIDisclosure.current(), key: key)
    } catch {
      logger.error("Saving the key failed: \(error)")
      problem = LocalizedStringResource("Couldn’t save the key.")
      return false
    }
    problem = nil
    read()
    engineBecameReady()
    return true
  }

  /// Records that the Wearer agreed to the current disclosure for the key
  /// already saved, and starts the Notes that waited for it. Returns whether
  /// it was recorded; when not, `problem` says why.
  func agree() -> Bool {
    do {
      try setup.agree(to: OpenAIDisclosure.current())
    } catch {
      logger.error("Recording the agreement failed: \(error)")
      problem = LocalizedStringResource("Couldn’t save your agreement.")
      return false
    }
    problem = nil
    refresh()
    return true
  }

  /// Forgets why the last key was not saved: the Wearer is changing it.
  func clearProblem() {
    problem = nil
  }

  func removeKey() {
    do {
      try setup.reset()
      read()
    } catch {
      logger.error("Removing the key failed: \(error)")
      problem = LocalizedStringResource("Couldn’t remove the key.")
    }
  }

  /// What the Wearer reads while a stage cannot run.
  var blockText: LocalizedStringResource? {
    switch block {
    case .openAIKeyNeeded:
      LocalizedStringResource(
        "Until you add your OpenAI key, Recordings wait safely on this iPhone.")
    case .openAIAgreementNeeded:
      LocalizedStringResource(
        "What’s sent to OpenAI has changed. Until you agree, Recordings wait safely on this iPhone."
      )
    case .appleIntelligenceUnavailable:
      LocalizedStringResource(
        "Apple Intelligence can’t write Notes now. Recordings wait safely until you set Writing to Automatic or OpenAI."
      )
    case .onDeviceTranscriptionUnavailable:
      LocalizedStringResource(
        "This iPhone can’t transcribe on its own. Recordings wait safely until you set Transcription to Automatic or OpenAI."
      )
    case nil: nil
    }
  }

  /// What Settings shows while Notes can't be made: the Keychain refused to
  /// be read, or a stage cannot run.
  var setupProblem: LocalizedStringResource? {
    cannotReadKey ? LocalizedStringResource("Couldn’t read your OpenAI key.") : blockText
  }

  private func read() {
    let device = apple()
    isAppleIntelligenceAvailable = device.writing == .available
    canTranscribeOnDevice = device.transcription
    do {
      hasOpenAIKey = try setup.hasKey()
      needsAgreement = try setup.needsAgreement()
      let plans = try selection.plans()
      block = plans.block
      if case .runs(let engines) = plans.writing { writers = engines } else { writers = [] }
      isReady = block == nil
      cannotReadKey = false
      if let block {
        logger.info("A stage cannot run: \(String(describing: block), privacy: .public)")
      }
    } catch {
      logger.error("Reading the Engine setup failed: \(error)")
      hasOpenAIKey = false
      needsAgreement = false
      block = nil
      writers = []
      isReady = false
      cannotReadKey = true
    }
  }
}
