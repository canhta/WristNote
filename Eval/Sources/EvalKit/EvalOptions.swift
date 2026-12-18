import EngineKit
import Foundation
import NoteKit

/// The `eval` command line:
///
///     eval [--set dev|golden|templates] [--engine openai|apple] [--spoken-language en|vi] [--fixtures <root>] [--results <dir>] [--cassettes <dir>] [--env <file>]
///       [--runs <n>] [--filter kind=<k>,lang=<l>,cond=<c>] [--sample <n>] [--no-keywords] [--no-judge] [--inference openai|opencode-go] [--transcription live|replay|reference|openai] [--judge-model <id>] [--show-items] [--extraction-model <id>]
///       [--reasoning-effort none|low|medium|high|xhigh|max] [--extraction-prompt 3|4]
public struct EvalOptions: Sendable {
  public var fixtureSet = FixtureSet.dev
  /// The Engine the run scores (`--engine`).
  public var engine = EvalEngine.openai
  /// The language the Apple Engine transcribes in (`--spoken-language`), as
  /// the app's Wearer preferred it; `nil` takes this Mac's preferred
  /// languages, as the app does.
  public var spokenLanguage: SpokenLanguage?
  /// The folder holding one folder per set.
  public var fixturesRoot = URL(fileURLWithPath: "Eval/Fixtures", isDirectory: true)
  /// Where a run writes its record and report; `nil` writes none. `--results`
  /// sets it and `commandLine(_:)` defaults it, so code that builds options
  /// itself, tests above all, never writes into the repository.
  public var results: URL?
  /// Where the `eval` command writes reports unless `--results` says otherwise.
  public static let defaultResults = URL(fileURLWithPath: "Eval/Results", isDirectory: true)
  /// The endpoint for text-model calls, from `--inference`; `nil` takes the
  /// env file's `EVAL_INFERENCE`, else OpenAI.
  public var inference: Inference?
  /// What the Engine extracts from: its own transcription of the audio, the
  /// transcription the cassettes recorded (`--transcription replay`), or the
  /// fixture's reference transcript (`--transcription reference`).
  public var transcription = TranscriptionSource.live
  /// The model that judges, by ID (`--judge-model`), instead of
  /// `ModelConfiguration.judge`.
  public var judgeModel: String?
  /// Where `eval record` writes the dev set's cassettes and their baseline.
  public var cassettes = URL(fileURLWithPath: "Eval/Cassettes", isDirectory: true)
  public var envFile = URL(fileURLWithPath: "privates/.env")
  public var keywords = true
  /// Whether the judge matches Items and checks the Notes against the gold
  /// questions; off, Items match by the keyword rule (ADR-0009).
  public var judge = true
  public var showItems = false
  /// How many times every fixture runs: 3 for a decision (a golden run or a
  /// comparison), 1 for a dev run, unless `--runs` says otherwise.
  public var runs = 1
  /// Only the dev fixtures in these cells of the taxonomy run.
  public var filter = FixtureFilter.all
  /// Run this many fixtures, spread over the taxonomy.
  public var sample: Int?
  /// A configured candidate to extract with, instead of the app's model.
  public var extractionModel: String?
  public var reasoningEffort: ReasoningEffort?
  /// The note-extraction prompt to send instead of the app's: the candidate
  /// that writes Templates (ADR-0012) runs here until its gate passes (#77).
  public var extractionPrompt: Prompt?
  /// A built-in Template to write every fixture's Note with, instead of
  /// Default (ADR-0012). It needs a prompt that takes Templates.
  public var template: TemplateID?

  /// The note-extraction prompts a run may choose, by version.
  public static let extractionPrompts = [Prompt.noteExtraction, .noteExtractionCandidate]

  /// The note-extraction prompt with `version`; nil for any other.
  static func extractionPrompt(version text: String) -> Prompt? {
    extractionPrompts.first { "\($0.version)" == text }
  }

  /// The folder of the chosen set under the fixtures root.
  public var fixtures: URL {
    fixturesRoot.appending(path: fixtureSet.rawValue, directoryHint: .isDirectory)
  }

  /// The app's model configuration with the extraction model and reasoning
  /// effort this run asks for. Throws when the model is not a configured
  /// candidate.
  public func configuration() throws -> ModelConfiguration {
    if engine == .apple {
      guard extractionModel == nil, reasoningEffort == nil, extractionPrompt == nil, template == nil
      else { throw AppleEngineIsFixed() }
      return .apple
    }
    var current = ModelConfiguration.current
    if let extractionPrompt { current = current.extracting(with: extractionPrompt) }
    if let template, template != .default, !current.extractionPrompt.takesTemplate {
      throw TemplateNeedsPrompt(template: template.rawValue, prompt: current.extractionPrompt.id)
    }
    guard extractionModel != nil || reasoningEffort != nil else { return current }
    guard let id = extractionModel ?? current.memoExtraction?.id else {
      throw ModelConfiguration.UnknownExtractionModel(modelID: "none")
    }
    return try current.extracting(with: id, reasoningEffort: reasoningEffort)
  }

  /// The runs a decision takes (ADR-0009): the Engine varies from run to run.
  public static let decisionRuns = 3

  /// The endpoint's name for a report.
  public var inferenceName: String { (inference ?? .openai).rawValue }

  /// Parses the command line. `comparing` is for `eval compare`, which is a
  /// decision whatever the set.
  /// The options of a command line: `init(_:)` with the results folder
  /// defaulted to `defaultResults`.
  public static func commandLine(_ arguments: [String]) throws -> EvalOptions {
    var options = try EvalOptions(arguments)
    options.inference = try options.resolvedInference()
    options.results = options.results ?? defaultResults
    return options
  }

  /// The endpoint from the flag or the env file. A golden run that
  /// transcribes live does it on OpenAI whatever the env file says: OpenCode
  /// Go has no transcription model.
  func resolvedInference() throws -> Inference {
    fixtureSet == .golden && transcription == .live
      ? .openai : try Inference.resolve(flag: inference, envFile: envFile)
  }

  public init(_ arguments: [String], comparing: Bool = false) throws {
    var arguments = arguments[...]
    var filtered = false
    var endpointChosen = false
    var requestedRuns: Int?
    while let argument = arguments.popFirst() {
      switch argument {
      case "--set":
        guard let name = arguments.popFirst(), let chosen = FixtureSet(rawValue: name) else {
          throw Usage()
        }
        fixtureSet = chosen
      case "--engine":
        guard let name = arguments.popFirst(), let chosen = EvalEngine(rawValue: name) else {
          throw Usage()
        }
        engine = chosen
      case "--spoken-language":
        guard let name = arguments.popFirst(), let chosen = SpokenLanguage(rawValue: name) else {
          throw Usage()
        }
        spokenLanguage = chosen
      case "--fixtures":
        guard let path = arguments.popFirst() else { throw Usage() }
        fixturesRoot = URL(fileURLWithPath: path, isDirectory: true)
      case "--results":
        guard let path = arguments.popFirst() else { throw Usage() }
        results = URL(fileURLWithPath: path, isDirectory: true)
      case "--cassettes":
        guard let path = arguments.popFirst() else { throw Usage() }
        cassettes = URL(fileURLWithPath: path, isDirectory: true)
      case "--env":
        guard let path = arguments.popFirst() else { throw Usage() }
        envFile = URL(fileURLWithPath: path)
      case "--runs":
        guard let count = arguments.popFirst().flatMap({ Int($0) }), count >= 1 else {
          throw Usage()
        }
        requestedRuns = count
      case "--filter":
        guard let text = arguments.popFirst() else { throw Usage() }
        filter = try FixtureFilter(text)
        filtered = true
      case "--sample":
        guard let count = arguments.popFirst().flatMap({ Int($0) }), count >= 1 else {
          throw Usage()
        }
        sample = count
      case "--extraction-model":
        guard let id = arguments.popFirst() else { throw Usage() }
        extractionModel = id
      case "--reasoning-effort":
        guard let name = arguments.popFirst(), let effort = ReasoningEffort(rawValue: name) else {
          throw Usage()
        }
        reasoningEffort = effort
      case "--extraction-prompt":
        guard let prompt = arguments.popFirst().flatMap(Self.extractionPrompt(version:)) else {
          throw Usage()
        }
        extractionPrompt = prompt
      case "--template":
        guard let id = arguments.popFirst(),
          Template.builtIn(TemplateID(id), in: .english) != nil
        else { throw Usage() }
        template = TemplateID(id)
      case "--inference":
        guard let name = arguments.popFirst(), let chosen = Inference(rawValue: name) else {
          throw Usage()
        }
        inference = chosen
        endpointChosen = chosen != .openai
      case "--transcription":
        guard let name = arguments.popFirst(), let source = TranscriptionSource(rawValue: name)
        else { throw Usage() }
        transcription = source
      case "--judge-model":
        guard let id = arguments.popFirst() else { throw Usage() }
        judgeModel = id
      case "--no-keywords":
        keywords = false
      case "--no-judge":
        judge = false
      case "--show-items":
        showItems = true
      default:
        throw Usage()
      }
    }
    runs = requestedRuns ?? (comparing || fixtureSet == .golden ? Self.decisionRuns : 1)
    if fixtureSet == .templates && template != nil { throw TemplateOnTemplates() }
    if comparing && engine != .openai { throw AppleEngineIsFixed() }
    if fixtureSet == .golden
      && (transcription == .replay || transcription == .openai
        || (endpointChosen && transcription == .live))
    {
      throw InferenceOnGolden()
    }
    if fixtureSet == .golden && showItems { throw ShowItemsOnGolden() }
    if fixtureSet == .golden && !judge { throw JudgeOffOnGolden() }
    if fixtureSet == .golden && (filtered || sample != nil) { throw FilterOnGolden() }
  }

  /// The Apple Engine runs Apple's models with its own prompts: nothing of
  /// the OpenAI Engine's configuration applies, and `eval compare` compares
  /// OpenAI configurations.
  public struct AppleEngineIsFixed: Error, CustomStringConvertible {
    public var description: String {
      "--engine apple runs the on-device model with the Apple prompts: --extraction-model, --reasoning-effort, --extraction-prompt and --template do not apply, and eval compare takes no --engine: name it in a system, `engine=apple`"
    }
  }

  /// No cassette holds held-out audio, and OpenCode Go cannot transcribe it.
  public struct InferenceOnGolden: Error, CustomStringConvertible {
    public var description: String {
      "--transcription replay and openai are refused for the golden set, which is never recorded and takes no mixed systems, and so is --inference opencode-go with live transcription, which Go cannot do: transcribe live on OpenAI, or extract from the reference transcript with --transcription reference (ADR-0008)"
    }
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval [--set dev|golden|templates] [--engine openai|apple] [--spoken-language en|vi] [--fixtures <root>] [--results <dir>] [--cassettes <dir>] [--env <file>] [--runs <n>] [--filter kind=<k>,lang=<l>,cond=<c>] [--sample <n>] [--no-keywords] [--no-judge] [--inference openai|opencode-go] [--transcription live|replay|reference|openai] [--judge-model <id>] [--show-items] [--extraction-model <id>] [--reasoning-effort <level>] [--extraction-prompt 3|4] [--template <built-in id>]"
    }
  }

  /// A Template reaches the model only through a prompt that takes one.
  public struct TemplateNeedsPrompt: Error, CustomStringConvertible {
    public let template: String
    public let prompt: String
    public var description: String {
      "Template \"\(template)\" needs a note-extraction prompt that takes Templates, and \(prompt) is sent none: add --extraction-prompt 4"
    }
  }

  /// Every fixture of the templates set carries its own Template.
  public struct TemplateOnTemplates: Error, CustomStringConvertible {
    public var description: String {
      "--template is refused for the templates set: each of its fixtures carries its own Template"
    }
  }

  /// A filtered golden score would show how the held-out set does in one cell.
  public struct FilterOnGolden: Error, CustomStringConvertible {
    public var description: String {
      "--filter and --sample are refused for the golden set: it reports per kind and in total only (ADR-0008)"
    }
  }

  /// A decision is made on the calibrated judge, never on the keyword rule.
  public struct JudgeOffOnGolden: Error, CustomStringConvertible {
    public var description: String {
      "--no-judge is refused for the golden set: a decision is scored by the calibrated judge (ADR-0009)"
    }
  }

  /// Items and transcripts of a golden fixture would feed prompt edits.
  public struct ShowItemsOnGolden: Error, CustomStringConvertible {
    public var description: String {
      "--show-items is refused for the golden set: it is held out and never feeds a prompt edit (ADR-0008)"
    }
  }
}

/// An Engine Eval can score.
public enum EvalEngine: String, Sendable, CaseIterable {
  case openai
  /// On-device transcription and Foundation Models (#21). It needs a Mac
  /// with Apple Intelligence ready.
  case apple

  /// The name a report gives it.
  public var name: String {
    switch self {
    case .openai: "OpenAI"
    case .apple: "Apple"
    }
  }
}
