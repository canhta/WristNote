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

/// Where the Wearer wants transcription to run (ADR-0004); `WritingSetting`
/// is writing's.
public enum StageSetting: String, CaseIterable, Codable, Hashable, Sendable {
  /// For transcription, OpenAI with a key and on this iPhone without one;
  /// for writing, Apple when it can run on this iPhone, else OpenAI with a
  /// key, and a failed Apple stage runs again on OpenAI.
  case automatic
  /// On this iPhone only, never sent to OpenAI.
  case apple
  /// OpenAI, with the Wearer's key.
  case openAI
}

/// Where the Wearer wants writing to run, or that nothing is written
/// (ADR-0004).
public enum WritingSetting: String, CaseIterable, Codable, Hashable, Sendable {
  case automatic
  case apple
  case openAI
  /// Notes keep their transcript and nothing is written from it: for a
  /// Wearer who takes the transcript elsewhere.
  case transcriptOnly

  /// Where writing runs; nil when nothing is written.
  var stage: StageSetting? {
    switch self {
    case .automatic: .automatic
    case .apple: .apple
    case .openAI: .openAI
    case .transcriptOnly: nil
    }
  }
}

/// The Wearer's choice for each stage, and the language on-device
/// transcription hears. Automatic for both stages until they choose, and the
/// first of English and Vietnamese in their preferred languages.
public struct EngineSettings: Codable, Hashable, Sendable {
  public var transcription: StageSetting
  public var writing: WritingSetting
  /// What Apple's transcriber listens for: it takes one locale, and the
  /// interface language says nothing about what the Wearer speaks (#107).
  public var spokenLanguage: SpokenLanguage

  public init(
    transcription: StageSetting = .automatic, writing: WritingSetting = .automatic,
    spokenLanguage: SpokenLanguage = .preferred()
  ) {
    self.transcription = transcription
    self.writing = writing
    self.spokenLanguage = spokenLanguage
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
    /// The Wearer wants nothing written: Notes are transcripts.
    case off

    /// The Engines to try, in order; none while the stage is blocked or off.
    public var engines: [EngineName] {
      if case .runs(let engines) = self { engines } else { [] }
    }
  }

  /// Why a stage has nothing to run on; its words and its remedy are in
  /// `EngineBlock.swift`. Thrown when an Engine is asked for meanwhile.
  public enum Block: Error, Hashable, Sendable {
    /// The stage needs an OpenAI key: the Wearer chose OpenAI, or chose
    /// Automatic where Apple cannot run it.
    case openAIKeyNeeded
    /// A key is saved, but under an older disclosure: the stage would run on
    /// OpenAI once the Wearer agrees to the current one.
    case openAIAgreementNeeded
    /// The Keychain refused to say whether a key is saved, so nothing is known
    /// to run until a read succeeds.
    case openAIKeyUnreadable
    /// The Wearer chose Apple for writing, which this iPhone cannot do now.
    case appleIntelligenceUnavailable(AppleIntelligence.Reason)
    /// The Wearer chose on-device transcription, which this iPhone cannot do.
    case onDeviceTranscriptionUnavailable
  }

  public struct Plans: Hashable, Sendable {
    public let transcription: Plan
    public let writing: Plan
    /// Why the setting or the key keeps OpenAI from writing a Template's
    /// sections; nil when it may.
    fileprivate let openAISections: SectionsBlock?

    /// Both stages, and with them a Template's sections, stopped by `block`.
    init(blockedBy block: Block) {
      self.init(
        transcription: .blocked(block), writing: .blocked(block), openAISections: .engine(block))
    }

    fileprivate init(transcription: Plan, writing: Plan, openAISections: SectionsBlock?) {
      self.transcription = transcription
      self.writing = writing
      self.openAISections = openAISections
    }

    /// Why nothing can write a Template's sections now, if so: a stage that
    /// cannot run, then OpenAI kept from them.
    public var sectionsBlock: SectionsBlock? { block.map(SectionsBlock.engine) ?? openAISections }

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
  private let appleEngine: @Sendable (SpokenLanguage) -> any Transcriber & NoteWriter
  private let openAIEngine:
    @Sendable (OpenAISetup) throws -> (any Transcriber & NoteWriter & SectionsWriter)?

  public init(
    openAI: OpenAISetup,
    settings: @escaping @Sendable () -> EngineSettings = { .stored() },
    apple: @escaping @Sendable () -> AppleCapabilities = { .current() },
    appleEngine: @escaping @Sendable (SpokenLanguage) -> any Transcriber & NoteWriter = {
      AppleEngine(spokenLanguage: $0)
    },
    openAIEngine:
      @escaping @Sendable (OpenAISetup) throws -> (any Transcriber & NoteWriter & SectionsWriter)? =
      { try $0.engine() }
  ) {
    self.openAI = openAI
    self.settings = settings
    self.apple = apple
    self.appleEngine = appleEngine
    self.openAIEngine = openAIEngine
  }

  public func plans() throws(Block) -> Plans {
    try plans(settings())
  }

  /// A key saved under an older disclosure plans as a key, and every stage
  /// that would use it waits for the Wearer to agree: running Apple instead
  /// would quietly change what makes their Notes.
  private func plans(_ settings: EngineSettings) throws(Block) -> Plans {
    let device = apple()
    let hasKey: Bool
    let needsAgreement: Bool
    do {
      hasKey = try openAI.hasKey()
      needsAgreement = try openAI.needsAgreement()
    } catch {
      throw .openAIKeyUnreadable
    }
    let writingBlock: Block? =
      switch device.writing {
      case .available: nil
      case .unavailable(let reason): .appleIntelligenceUnavailable(reason)
      }
    let transcriptionBlock: Block? =
      device.transcription ? nil : .onDeviceTranscriptionUnavailable
    func agreed(_ plan: Plan) -> Plan {
      guard needsAgreement, case .runs(let engines) = plan, engines.contains(.openAI)
      else { return plan }
      return .blocked(.openAIAgreementNeeded)
    }
    return Plans(
      transcription: agreed(
        Self.plan(
          settings.transcription, appleBlock: transcriptionBlock, hasKey: hasKey,
          automatic: hasKey ? [.openAI] : (transcriptionBlock == nil ? [.apple] : []))),
      writing: settings.writing.stage.map { setting in
        agreed(
          Self.plan(
            setting, appleBlock: writingBlock, hasKey: hasKey,
            automatic: (writingBlock == nil ? [.apple] : []) + (hasKey ? [.openAI] : [])))
      } ?? .off,
      openAISections: Self.sectionsBlock(
        settings.writing, hasKey: hasKey, needsAgreement: needsAgreement))
  }

  /// OpenAI alone writes a Template's sections, and only where the Wearer
  /// lets it write: never with Writing set to Apple or Transcript Only,
  /// whatever key is saved.
  private static func sectionsBlock(
    _ writing: WritingSetting, hasKey: Bool, needsAgreement: Bool
  ) -> SectionsBlock? {
    if writing == .apple { return .writingIsApple }
    if writing == .transcriptOnly { return .writingIsOff }
    if !hasKey { return .engine(.openAIKeyNeeded) }
    return needsAgreement ? .engine(.openAIAgreementNeeded) : nil
  }

  /// One stage's plan. Automatic transcribes on OpenAI whenever there is a
  /// key: on-device transcription that hears the wrong language "succeeds"
  /// with nonsense and never falls back, and Eval measured it worse on dev
  /// (#21/#98, `Eval/Results/apple-engine-dev-20261219.md`): Vietnamese SyER
  /// 32.6% vs 4.3%, English WER 15.2% vs 3.9%, Item F1 8.8 points lower.
  private static func plan(
    _ setting: StageSetting, appleBlock: Block?, hasKey: Bool, automatic: [EngineName]
  ) -> Plan {
    switch setting {
    case .apple:
      appleBlock.map(Plan.blocked) ?? .runs([.apple])
    case .openAI:
      hasKey ? .runs([.openAI]) : .blocked(.openAIKeyNeeded)
    case .automatic:
      automatic.isEmpty ? .blocked(.openAIKeyNeeded) : .runs(automatic)
    }
  }

  /// The Engine the plans make; while a stage is blocked, throws why.
  public func engine() throws(Block) -> StagedEngine {
    let settings = settings()
    let plans = try plans(settings)
    if let block = plans.block { throw block }
    let transcription = plans.transcription.engines
    let writing = plans.writing.engines
    let apple =
      transcription.contains(.apple) || writing.contains(.apple)
      ? appleEngine(settings.spokenLanguage) : nil
    let openAI: (any Transcriber & NoteWriter & SectionsWriter)?
    do {
      openAI =
        transcription.contains(.openAI) || writing.contains(.openAI) || plans.sectionsBlock == nil
        ? try openAIEngine(self.openAI) : nil
    } catch {
      throw .openAIKeyUnreadable
    }
    func stage(_ name: EngineName) -> (any Transcriber & NoteWriter)? {
      switch name {
      case .apple: apple
      case .openAI: openAI
      }
    }
    let transcribers: [any Transcriber] = transcription.compactMap(stage)
    let writers: [any NoteWriter] = writing.compactMap(stage)
    // The key went after the plan was made.
    guard !transcribers.isEmpty, plans.writing == .off || !writers.isEmpty else {
      throw .openAIKeyNeeded
    }
    let sections: Result<any SectionsWriter, SectionsBlock> =
      if let block = plans.sectionsBlock {
        .failure(block)
      } else if let openAI {
        .success(openAI)
      } else {
        .failure(.engine(.openAIKeyNeeded))
      }
    return StagedEngine(transcription: transcribers, writing: writers, sections: sections)
  }
}
