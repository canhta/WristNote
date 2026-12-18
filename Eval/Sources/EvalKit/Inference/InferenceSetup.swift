import EngineKit
import Foundation
import NoteKit

/// What a run talks to: the endpoint, its key, and whether transcription is
/// replayed. The commands build their Engine and judge through it, so every
/// call of a run shares one transport (and one Go session).
public struct InferenceSetup: Sendable {
  public let inference: Inference
  private let key: String
  private let transport: any HTTPTransport
  private let goTransport: OpenCodeGoTransport?
  private let ledger: CostLedger
  private let verdicts: VerdictCache
  private let replayed: [UUID: ReplayedTranscription.Recording]?
  private let judgeModelID: String?
  /// The one language the Apple Engine transcribes in (`--spoken-language`);
  /// `nil` for each fixture's own, from `languages`.
  private let spokenLanguage: SpokenLanguage?
  /// Each fixture's language, by the note ID it runs under.
  private let languages: [UUID: SpokenLanguage]

  public init(
    inference: Inference, key: String, transport: any HTTPTransport = URLSessionTransport(),
    replayed: [UUID: ReplayedTranscription.Recording]? = nil, judgeModel: String? = nil,
    spokenLanguage: SpokenLanguage? = nil, languages: [UUID: SpokenLanguage] = [:],
    savings: Savings = Savings()
  ) {
    self.inference = inference
    self.spokenLanguage = spokenLanguage
    self.languages = languages
    self.key = key
    self.replayed = replayed
    self.judgeModelID = judgeModel
    let ledger = CostLedger()
    self.ledger = ledger
    verdicts = VerdictCache(
      ledger: ledger, directory: savings.verdictDirectory, fresh: savings.fresh)
    let costSaving = { (inner: any HTTPTransport) in
      CostSavingTransport(
        inner: inner, ledger: ledger, flex: savings.flex, reuseTranscriptions: !savings.fresh)
    }
    switch inference {
    case .openai:
      goTransport = nil
      self.transport = costSaving(transport)
    case .opencodeGo:
      let go = OpenCodeGoTransport(inner: transport)
      goTransport = go
      self.transport = costSaving(go)
    }
  }

  /// How a run saves money (`CostSavingTransport`, `VerdictCache`).
  public struct Savings: Sendable {
    /// Whether text calls go on Flex; `--standard` turns it off, for a run
    /// that measures latency.
    public var flex = true
    /// `--fresh`: every transcription is paid again and every verdict asked
    /// again.
    public var fresh = false
    /// Where verdicts are kept across runs; `nil` keeps them in memory only.
    public var verdictDirectory: URL?

    /// What a command line asks for. A golden run keeps no verdict on disk.
    public init(options: EvalOptions) {
      self.init(
        flex: !options.standard, fresh: options.fresh,
        verdictDirectory: options.fixtureSet == .golden ? nil : VerdictCache.defaultDirectory)
    }

    public init(flex: Bool = true, fresh: Bool = false, verdictDirectory: URL? = nil) {
      self.flex = flex
      self.fresh = fresh
      self.verdictDirectory = verdictDirectory
    }
  }

  /// The setup a command line asks for: the endpoint from the flag or the env
  /// file, its key from the env file, and with `--transcription replay` the
  /// transcriptions of the dev cassettes.
  public init(options: EvalOptions) throws {
    let inference = try Inference.resolve(flag: options.inference, envFile: options.envFile)
    let replayed =
      options.transcription == .replay
      ? try ReplayedTranscription.load(
        from: CassetteFolder(root: options.cassettes, set: .dev).cassettes) : nil
    if let replayed, replayed.isEmpty {
      throw CassetteFolder.NoCassettes(folder: options.cassettes.path())
    }
    self.init(
      inference: inference,
      key: try Secrets.value(named: inference.keyName, envFile: options.envFile),
      replayed: replayed, judgeModel: options.judgeModel,
      spokenLanguage: options.spokenLanguage,
      languages: try Evaluation.spokenLanguages(in: options.fixtures),
      savings: Savings(options: options))
  }

  public func openAIEngine(configuration: ModelConfiguration = .current) -> OpenAIEngine {
    OpenAIEngine(apiKey: key, configuration: configuration, transport: transport)
  }

  /// The Engine to run: each stage where `configuration` puts it, with
  /// transcription replayed when asked. An Apple stage needs this Mac to run
  /// it.
  public func engine(configuration: ModelConfiguration) throws -> any Engine {
    let transcription = configuration.transcriptionEngine
    let writing = configuration.writingEngine
    let device = AppleCapabilities.current()
    if transcription == .apple && !device.transcription {
      throw AppleStageUnavailable(stage: "transcription", state: "SpeechTranscriber unavailable")
    }
    if writing == .apple && device.writing != .available {
      throw AppleStageUnavailable(stage: "extraction", state: "\(device.writing)")
    }
    let apple = FixtureLanguageAppleEngine(
      languages: spokenLanguage == nil ? languages : [:], fallback: spokenLanguage ?? .preferred())
    let openAI = openAIEngine(configuration: configuration)
    func stage(_ name: EngineName) -> any Transcriber & NoteWriter {
      switch name {
      case .apple: apple
      case .openAI: openAI
      }
    }
    let engine = StagedEngine(transcription: [stage(transcription)], writing: [stage(writing)])
    guard let replayed else { return engine }
    return ReplayEngine(inner: engine, transcripts: replayed)
  }

  public func judge() throws -> OpenAIJudge {
    OpenAIJudge(
      engine: openAIEngine(), model: try ModelConfiguration.judgeModel(id: judgeModelID),
      reasoningEffort: ModelConfiguration.judgeReasoningEffort, cache: verdicts)
  }

  /// What the run has paid OpenAI so far, and what its caches saved.
  public func costSummary() async -> CostSummary { await ledger.summary() }

  /// What the run spent on Go; `nil` when it did not use Go.
  public func goUsage() async -> GoUsage? { await goTransport?.usage() }

  /// `goUsage` as report lines.
  public func usageLines() async -> [String] {
    guard let usage = await goUsage() else { return [] }
    return [
      "Go usage            \(usage.calls) calls (\(usage.failedCalls) failed), allowance \(String(format: "%.4f", usage.allowance)), list-price estimate \(EvalCommand.dollars(Decimal(usage.listCost))), tokens in \(usage.inputTokens) out \(usage.outputTokens)"
    ]
  }
}

/// A stage set to Apple cannot run on this Mac.
public struct AppleStageUnavailable: Error, CustomStringConvertible {
  public let stage: String
  public let state: String
  public var description: String {
    "Apple \(stage) cannot run on this Mac, which reports \(state). Apple extraction needs Apple Intelligence ready, with Siri in the Mac's language (System Settings > Apple Intelligence & Siri)"
  }
}

extension ModelConfiguration {
  /// The reasoning effort the judge asks for: none, so a verdict is a short
  /// answer rather than a long think.
  public static let judgeReasoningEffort: ReasoningEffort? = .off

  public struct UnknownJudgeModel: Error, CustomStringConvertible {
    public let modelID: String
    public var description: String {
      "\(modelID) is not a known model for the judge; known: \((candidatesForJudge).map(\.id).joined(separator: ", "))"
    }
  }

  private static var candidatesForJudge: [TextModel] {
    [judge, independentJudge] + extractionCandidates
  }

  /// The judge's model: `id` among the configured models, or
  /// `ModelConfiguration.judge` when there is none.
  public static func judgeModel(id: String?) throws -> TextModel {
    guard let id else { return judge }
    guard let model = candidatesForJudge.first(where: { $0.id == id }) else {
      throw UnknownJudgeModel(modelID: id)
    }
    return model
  }
}
