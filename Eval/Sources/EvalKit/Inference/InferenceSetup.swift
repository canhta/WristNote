import EngineKit
import Foundation
import NoteKit

/// What a run talks to: the OpenAI key, and whether transcription is
/// replayed. The commands build their Engine and judge through it, so every
/// call of a run shares one transport.
public struct InferenceSetup: Sendable {
  private let key: String
  private let transport: any HTTPTransport
  private let replayed: [UUID: ReplayedTranscription.Recording]?
  private let judgeModelID: String?
  /// The one language the Apple Engine transcribes in (`--spoken-language`);
  /// `nil` for each fixture's own, from `languages`.
  private let spokenLanguage: SpokenLanguage?
  /// Each fixture's language, by the note ID it runs under.
  private let languages: [UUID: SpokenLanguage]

  public init(
    key: String, transport: any HTTPTransport = URLSessionTransport(),
    replayed: [UUID: ReplayedTranscription.Recording]? = nil, judgeModel: String? = nil,
    spokenLanguage: SpokenLanguage? = nil, languages: [UUID: SpokenLanguage] = [:]
  ) {
    self.spokenLanguage = spokenLanguage
    self.languages = languages
    self.key = key
    self.replayed = replayed
    self.judgeModelID = judgeModel
    self.transport = transport
  }

  /// The setup a command line asks for: the OpenAI key from the env file, and
  /// with `--transcription replay` the transcriptions of the dev cassettes.
  public init(options: EvalOptions) throws {
    let replayed =
      options.transcription == .replay
      ? try ReplayedTranscription.load(
        from: CassetteFolder(root: options.cassettes, set: .dev).cassettes) : nil
    if let replayed, replayed.isEmpty {
      throw CassetteFolder.NoCassettes(folder: options.cassettes.path())
    }
    self.init(
      key: try Secrets.value(named: "OPENAI_API_KEY", envFile: options.envFile),
      replayed: replayed, judgeModel: options.judgeModel,
      spokenLanguage: options.spokenLanguage,
      languages: try Evaluation.spokenLanguages(in: options.fixtures))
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
      reasoningEffort: ModelConfiguration.judgeReasoningEffort)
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
      "\(modelID) is not a known model for the judge; known: \(extractionCandidates.map(\.id).joined(separator: ", "))"
    }
  }

  /// The judge's model: `id` among the configured models, or
  /// `ModelConfiguration.judge` when there is none.
  public static func judgeModel(id: String?) throws -> TextModel {
    guard let id else { return judge }
    guard let model = extractionCandidates.first(where: { $0.id == id }) else {
      throw UnknownJudgeModel(modelID: id)
    }
    return model
  }
}
