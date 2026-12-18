import EngineKit
import Foundation

/// What a run talks to: the endpoint, its key, and whether transcription is
/// replayed. The commands build their Engine and judge through it, so every
/// call of a run shares one transport (and one Go session).
public struct InferenceSetup: Sendable {
  public let inference: Inference
  private let key: String
  private let transport: any HTTPTransport
  private let goTransport: OpenCodeGoTransport?
  private let replayed: [UUID: ReplayedTranscription.Recording]?
  private let judgeModelID: String?
  /// The Apple Engine's spoken language, when the run scores the Apple
  /// Engine; `nil` for the OpenAI Engine.
  private let apple: SpokenLanguage?

  public init(
    inference: Inference, key: String, transport: any HTTPTransport = URLSessionTransport(),
    replayed: [UUID: ReplayedTranscription.Recording]? = nil, judgeModel: String? = nil,
    apple: SpokenLanguage? = nil
  ) {
    self.inference = inference
    self.apple = apple
    self.key = key
    self.replayed = replayed
    self.judgeModelID = judgeModel
    switch inference {
    case .openai:
      goTransport = nil
      self.transport = transport
    case .opencodeGo:
      let go = OpenCodeGoTransport(inner: transport)
      goTransport = go
      self.transport = go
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
      apple: options.engine == .apple ? options.spokenLanguage ?? .preferred() : nil)
  }

  public func openAIEngine(configuration: ModelConfiguration = .current) -> OpenAIEngine {
    OpenAIEngine(apiKey: key, configuration: configuration, transport: transport)
  }

  /// The Engine to run: Apple's or OpenAI's, with transcription replayed
  /// when asked. The Apple Engine needs Apple Intelligence on this Mac.
  public func engine(configuration: ModelConfiguration) throws -> any Engine {
    let engine: any Engine
    if let apple {
      let state = AppleIntelligence.current()
      guard state == .available else { throw AppleIntelligenceUnavailable(state: state) }
      engine = AppleEngine(spokenLanguage: apple)
    } else {
      engine = openAIEngine(configuration: configuration)
    }
    guard let replayed else { return engine }
    return ReplayEngine(inner: engine, transcripts: replayed)
  }

  public func judge() throws -> OpenAIJudge {
    OpenAIJudge(
      engine: openAIEngine(), model: try ModelConfiguration.judgeModel(id: judgeModelID),
      reasoningEffort: ModelConfiguration.judgeReasoningEffort)
  }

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

/// The Apple Engine cannot run on this Mac.
public struct AppleIntelligenceUnavailable: Error, CustomStringConvertible {
  public let state: AppleIntelligence
  public var description: String {
    "--engine apple needs Apple Intelligence on this Mac, which reports \(state) (System Settings > Apple Intelligence & Siri)"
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
