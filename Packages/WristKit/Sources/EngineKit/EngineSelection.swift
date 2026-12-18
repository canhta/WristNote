import Foundation
import FoundationModels
import NoteKit
import Speech

/// Whether this device can write Notes with Apple's on-device model.
public enum AppleIntelligence: Hashable, Sendable {
  case available
  case unavailable(Reason)

  /// `SystemLanguageModel.Availability.UnavailableReason`
  /// (developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum/unavailablereason).
  public enum Reason: Hashable, Sendable {
    /// The device does not support Apple Intelligence.
    case deviceNotEligible
    /// The Wearer turned Apple Intelligence off.
    case appleIntelligenceNotEnabled
    /// The model is not ready: still downloading, or Apple Intelligence is
    /// waiting on a setting such as Siri's language matching the device's.
    case modelNotReady
  }

  /// This device's state, from `SystemLanguageModel.default.availability`.
  public static func current() -> AppleIntelligence {
    switch SystemLanguageModel.default.availability {
    case .available: .available
    case .unavailable(.deviceNotEligible): .unavailable(.deviceNotEligible)
    case .unavailable(.appleIntelligenceNotEnabled): .unavailable(.appleIntelligenceNotEnabled)
    case .unavailable: .unavailable(.modelNotReady)
    }
  }
}

/// Where the Wearer wants one stage of making a Note to run (ADR-0004).
public enum StageSetting: String, CaseIterable, Codable, Hashable, Sendable {
  /// Apple when it can run the stage on this iPhone, else OpenAI with a key;
  /// a failed Apple stage runs again on OpenAI.
  case automatic
  /// On this iPhone only, never sent to OpenAI.
  case apple
  /// OpenAI, with the Wearer's key.
  case openAI
}

/// The Wearer's choice for each stage. Automatic for both until they choose.
public struct EngineSettings: Codable, Hashable, Sendable {
  public var transcription: StageSetting
  public var writing: StageSetting

  public init(transcription: StageSetting = .automatic, writing: StageSetting = .automatic) {
    self.transcription = transcription
    self.writing = writing
  }

  public static let defaultsKey = "engineSettings"

  /// The Wearer's choice, or Automatic for both before they make one.
  public static func stored(in defaults: UserDefaults = .standard) -> EngineSettings {
    defaults.data(forKey: defaultsKey).flatMap {
      try? JSONDecoder().decode(EngineSettings.self, from: $0)
    } ?? EngineSettings()
  }

  public func store(in defaults: UserDefaults = .standard) throws {
    defaults.set(try JSONEncoder().encode(self), forKey: Self.defaultsKey)
  }
}

/// What this iPhone can run on device: Apple's transcription, and Apple
/// Intelligence for writing.
public struct AppleCapabilities: Hashable, Sendable {
  public var transcription: Bool
  public var writing: AppleIntelligence

  public init(transcription: Bool, writing: AppleIntelligence) {
    self.transcription = transcription
    self.writing = writing
  }

  /// From `SpeechTranscriber.isAvailable` and `AppleIntelligence.current()`.
  public static func current() -> AppleCapabilities {
    AppleCapabilities(transcription: SpeechTranscriber.isAvailable, writing: .current())
  }
}

/// The Engine the Wearer's setting makes on this iPhone (ADR-0004): for each
/// stage, the Engines to try in order.
public struct EngineSelection: Sendable {
  /// One stage's plan.
  public enum Plan: Hashable, Sendable {
    /// The Engines to try, in order.
    case runs([EngineName])
    /// Nothing can run the stage until the Wearer acts.
    case blocked(Block)
  }

  /// Why a stage has nothing to run on.
  public enum Block: Hashable, Sendable {
    /// The stage needs an OpenAI key: the Wearer chose OpenAI, or chose
    /// Automatic where Apple cannot run it.
    case openAIKeyNeeded
    /// The Wearer chose Apple for writing, which this iPhone cannot do now.
    case appleIntelligenceUnavailable(AppleIntelligence.Reason)
    /// The Wearer chose on-device transcription, which this iPhone cannot do.
    case onDeviceTranscriptionUnavailable
  }

  public struct Plans: Hashable, Sendable {
    public let transcription: Plan
    public let writing: Plan

    /// The first stage that cannot run, if any.
    public var block: Block? {
      for plan in [transcription, writing] {
        if case .blocked(let block) = plan { return block }
      }
      return nil
    }
  }

  private let openAI: OpenAISetup
  private let settings: @Sendable () -> EngineSettings
  private let apple: @Sendable () -> AppleCapabilities
  private let appleEngine: @Sendable () -> any Transcriber & NoteWriter
  private let openAIEngine: @Sendable (OpenAISetup) throws -> (any Transcriber & NoteWriter)?

  public init(
    openAI: OpenAISetup,
    settings: @escaping @Sendable () -> EngineSettings = { .stored() },
    apple: @escaping @Sendable () -> AppleCapabilities = { .current() },
    appleEngine: @escaping @Sendable () -> any Transcriber & NoteWriter = { AppleEngine() },
    openAIEngine: @escaping @Sendable (OpenAISetup) throws -> (any Transcriber & NoteWriter)? = {
      try $0.engine()
    }
  ) {
    self.openAI = openAI
    self.settings = settings
    self.apple = apple
    self.appleEngine = appleEngine
    self.openAIEngine = openAIEngine
  }

  public func plans() throws -> Plans {
    let settings = settings()
    let device = apple()
    let hasKey = try openAI.isReady()
    let writingBlock: Block? =
      switch device.writing {
      case .available: nil
      case .unavailable(let reason): .appleIntelligenceUnavailable(reason)
      }
    return Plans(
      transcription: Self.plan(
        settings.transcription,
        appleBlock: device.transcription
          ? nil : .onDeviceTranscriptionUnavailable, hasKey: hasKey),
      writing: Self.plan(settings.writing, appleBlock: writingBlock, hasKey: hasKey))
  }

  private static func plan(_ setting: StageSetting, appleBlock: Block?, hasKey: Bool) -> Plan {
    switch setting {
    case .apple:
      return appleBlock.map(Plan.blocked) ?? .runs([.apple])
    case .openAI:
      return hasKey ? .runs([.openAI]) : .blocked(.openAIKeyNeeded)
    case .automatic:
      let names = (appleBlock == nil ? [EngineName.apple] : []) + (hasKey ? [.openAI] : [])
      return names.isEmpty ? .blocked(.openAIKeyNeeded) : .runs(names)
    }
  }

  /// The Engine the plans make, or nil while a stage is blocked.
  public func engine() throws -> StagedEngine? {
    let plans = try plans()
    guard case .runs(let transcription) = plans.transcription,
      case .runs(let writing) = plans.writing
    else { return nil }
    let apple = transcription.contains(.apple) || writing.contains(.apple) ? appleEngine() : nil
    let openAI =
      transcription.contains(.openAI) || writing.contains(.openAI)
      ? try openAIEngine(openAI) : nil
    func stage(_ name: EngineName) -> (any Transcriber & NoteWriter)? {
      switch name {
      case .apple: apple
      case .openAI: openAI
      }
    }
    let transcribers: [any Transcriber] = transcription.compactMap(stage)
    let writers: [any NoteWriter] = writing.compactMap(stage)
    guard !transcribers.isEmpty, !writers.isEmpty else { return nil }
    return StagedEngine(transcription: transcribers, writing: writers)
  }
}
