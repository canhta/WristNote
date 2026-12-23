import Foundation
import NoteKit
import Observation
import os

/// Where each stage of making a Note runs now (ADR-0004), and the Wearer's
/// actions on the OpenAI key. The screens read `plans` and never work out
/// again what the setting, the key and this iPhone make of a stage. The key
/// goes straight from the text field into the Keychain and is never read back
/// for display.
@MainActor @Observable
public final class EngineSetup {
  /// Why the Wearer's last action on the key was not done; the app has the
  /// words.
  public enum Problem: Hashable, Sendable {
    case keyMissing
    case keyRefused
    case keyNotSaved
    case agreementNotSaved
    case keyNotRemoved
  }

  /// The Wearer's choice for each stage. Changing it is stored at once, and
  /// Notes that waited are made when it lets a stage run.
  public var settings: EngineSettings {
    didSet {
      guard settings != oldValue else { return }
      do {
        try settings.store(in: defaults)
      } catch {
        logger.error("Storing the Engine settings failed: \(error)")
      }
      refresh()
    }
  }
  /// What runs each stage, or why it can't. While the Keychain can't be read,
  /// both are blocked by it.
  public private(set) var plans: EngineSelection.Plans
  /// Whether the Wearer saved an OpenAI key.
  public private(set) var hasOpenAIKey = false
  /// Whether the saved key was accepted under an older disclosure: the
  /// Wearer agrees to the current one and keeps the key.
  public private(set) var needsAgreement = false
  public private(set) var problem: Problem?

  /// Why a stage cannot run, while one cannot; its words and what the Wearer
  /// does about it come with it (`EngineBlock.swift`).
  public var block: EngineSelection.Block? { plans.block }
  /// Why a Template's sections can't be written now, for a re-write and a
  /// preview.
  public var sectionsBlock: SectionsBlock? { plans.sectionsBlock }
  /// Whether both stages can run: Notes are made.
  public var isReady: Bool { block == nil }

  @ObservationIgnored private let setup: OpenAISetup
  @ObservationIgnored private let keyCheck: OpenAIKeyCheck
  @ObservationIgnored private let selection: EngineSelection
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let engineBecameReady: @MainActor () -> Void
  private let logger = Logger(category: "EngineSetup")

  /// - Parameters:
  ///   - selection: Plans the stages from the settings in `defaults` and the
  ///     key in `setup`.
  ///   - engineBecameReady: Starts the Notes that waited, in work the app
  ///     owns: nothing here waits for them.
  public init(
    setup: OpenAISetup, keyCheck: OpenAIKeyCheck, selection: EngineSelection,
    defaults: UserDefaults = .standard, engineBecameReady: @escaping @MainActor () -> Void
  ) {
    self.setup = setup
    self.keyCheck = keyCheck
    self.selection = selection
    self.defaults = defaults
    self.engineBecameReady = engineBecameReady
    settings = .stored(in: defaults)
    plans = Self.plans(of: selection)
    read()
  }

  /// Reads the plans again, as Apple Intelligence can become ready (its
  /// model finished downloading) or the Keychain readable while the app runs,
  /// and starts the Notes that waited when both stages became able to run.
  public func refresh() {
    let wasReady = isReady
    read()
    if isReady && !wasReady { engineBecameReady() }
  }

  /// Asks OpenAI about the key, then records that the Wearer accepted the
  /// disclosure and saves the key, and starts the Notes that were waiting for
  /// it without waiting for them. A key OpenAI refuses is not saved; one it
  /// could not be asked about is, and Recordings wait for it as for any key.
  /// Returns whether the key was saved; when not, `problem` says why.
  public func accept(key: String) async -> Bool {
    guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      problem = .keyMissing
      return false
    }
    if await keyCheck.check(key) == .refused {
      logger.info("OpenAI refused the key; not saved")
      problem = .keyRefused
      return false
    }
    do {
      try setup.accept(OpenAIDisclosure.current(), key: key)
    } catch {
      logger.error("Saving the key failed: \(error)")
      problem = .keyNotSaved
      return false
    }
    problem = nil
    read()
    // Even when the Engine was ready before: a new key also makes the Notes
    // that failed because OpenAI refused the old one.
    engineBecameReady()
    return true
  }

  /// Records that the Wearer agreed to the current disclosure for the key
  /// already saved, and starts the Notes that waited for it. Returns whether
  /// it was recorded; when not, `problem` says why.
  public func agree() -> Bool {
    do {
      try setup.agree(to: OpenAIDisclosure.current())
    } catch {
      logger.error("Recording the agreement failed: \(error)")
      problem = .agreementNotSaved
      return false
    }
    problem = nil
    refresh()
    return true
  }

  /// Forgets why the last key was not saved: the Wearer is changing it.
  public func clearProblem() {
    problem = nil
  }

  public func removeKey() {
    do {
      try setup.reset()
      read()
    } catch {
      logger.error("Removing the key failed: \(error)")
      problem = .keyNotRemoved
    }
  }

  private func read() {
    do {
      hasOpenAIKey = try setup.hasKey()
      needsAgreement = try setup.needsAgreement()
    } catch {
      logger.error("Reading the OpenAI key failed: \(error)")
      hasOpenAIKey = false
      needsAgreement = false
    }
    plans = Self.plans(of: selection)
    if let block {
      logger.info("A stage cannot run: \(String(describing: block), privacy: .public)")
    }
  }

  private static func plans(of selection: EngineSelection) -> EngineSelection.Plans {
    do {
      return try selection.plans()
    } catch {
      return EngineSelection.Plans(blockedBy: error)
    }
  }
}
