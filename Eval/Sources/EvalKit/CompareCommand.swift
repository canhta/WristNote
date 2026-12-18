import EngineKit
import Foundation
import NoteKit

/// One system in `eval compare`: the app's configuration with some changes,
/// written `key=value,key=value` (`extraction-model=gpt-6-luna,keywords=off`)
/// or `current` for the app's configuration as it is. `transcription=` and
/// `extraction=` (`apple` or `openai`) say where each stage runs (ADR-0004);
/// Apple extraction takes no OpenAI extraction setting.
public struct SystemSpec: Hashable, Sendable {
  public let text: String
  public let transcription: EngineName?
  public let extraction: EngineName?
  public let extractionModel: String?
  public let reasoningEffort: ReasoningEffort?
  public let keywords: Bool?
  public let languageHint: Bool?
  public let extractionPrompt: Prompt?
  public let template: TemplateID?

  public init(_ text: String) throws {
    self.text = text
    var transcription: EngineName?
    var extraction: EngineName?
    var extractionModel: String?
    var reasoningEffort: ReasoningEffort?
    var keywords: Bool?
    var languageHint: Bool?
    var extractionPrompt: Prompt?
    var template: TemplateID?
    if text != "current" {
      for pair in text.split(separator: ",") {
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { throw Invalid(text: text) }
        switch parts[0] {
        case "transcription":
          guard let chosen = EvalStages.engine(named: parts[1]) else { throw Invalid(text: text) }
          transcription = chosen
        case "extraction":
          guard let chosen = EvalStages.engine(named: parts[1]) else { throw Invalid(text: text) }
          extraction = chosen
        case "extraction-model": extractionModel = parts[1]
        case "reasoning-effort":
          guard let effort = ReasoningEffort(rawValue: parts[1]) else { throw Invalid(text: text) }
          reasoningEffort = effort
        case "keywords":
          guard ["on", "off"].contains(parts[1]) else { throw Invalid(text: text) }
          keywords = parts[1] == "on"
        case "language-hint":
          guard ["on", "off"].contains(parts[1]) else { throw Invalid(text: text) }
          languageHint = parts[1] == "on"
        case "extraction-prompt":
          guard let prompt = EvalOptions.extractionPrompt(version: parts[1]) else {
            throw Invalid(text: text)
          }
          extractionPrompt = prompt
        case "template":
          guard Template.builtIn(TemplateID(parts[1]), in: .english) != nil else {
            throw Invalid(text: text)
          }
          template = TemplateID(parts[1])
        default: throw Invalid(text: text)
        }
      }
      guard
        transcription != nil || extraction != nil || extractionModel != nil
          || reasoningEffort != nil || keywords != nil || languageHint != nil
          || extractionPrompt != nil || template != nil
      else {
        throw Invalid(text: text)
      }
    }
    self.transcription = transcription
    self.extraction = extraction
    self.extractionModel = extractionModel
    self.reasoningEffort = reasoningEffort
    self.keywords = keywords
    self.languageHint = languageHint
    self.extractionPrompt = extractionPrompt
    self.template = template
  }

  public struct Invalid: Error, CustomStringConvertible {
    public let text: String
    public var description: String {
      "not a system: \"\(text)\". Write `current` or key=value pairs of transcription (openai|apple), extraction (openai|apple), extraction-model, reasoning-effort, extraction-prompt (3|4), template (a built-in Template's ID), keywords (on|off) and language-hint (on|off), separated by commas"
    }
  }

  /// `options` with this system's changes applied.
  func apply(to options: EvalOptions) -> EvalOptions {
    var options = options
    options.stages.transcription = transcription ?? options.stages.transcription
    options.stages.extraction = extraction ?? options.stages.extraction
    options.extractionModel = extractionModel ?? options.extractionModel
    options.reasoningEffort = reasoningEffort ?? options.reasoningEffort
    options.keywords = keywords ?? options.keywords
    options.languageHint = languageHint ?? options.languageHint
    options.extractionPrompt = extractionPrompt ?? options.extractionPrompt
    options.template = template ?? options.template
    return options
  }
}

/// The `eval compare` command line:
///
///     eval compare <A> <B> [--set dev|golden|templates] [--fixtures <root>] [--results <dir>]
///       [--env <file>] [--runs <n>] [--filter ...] [--sample <n>] [--no-judge]
///
/// A and B are `SystemSpec`s. The options other than the systems apply to both.
public struct CompareOptions: Sendable {
  public let a: SystemSpec
  public let b: SystemSpec
  /// The options both systems share: the set, the runs, the filter.
  public private(set) var shared: EvalOptions

  public init(_ arguments: [String]) throws {
    guard arguments.count >= 2, !arguments[0].hasPrefix("--"), !arguments[1].hasPrefix("--") else {
      throw Usage()
    }
    a = try SystemSpec(arguments[0])
    b = try SystemSpec(arguments[1])
    shared = try EvalOptions(Array(arguments.dropFirst(2)), comparing: true)
  }

  /// The options of a command line: `init(_:)` with the results folder
  /// defaulted to `EvalOptions.defaultResults`.
  public static func commandLine(_ arguments: [String]) throws -> CompareOptions {
    var options = try CompareOptions(arguments)
    options.shared.inference = try options.shared.resolvedInference()
    options.shared.results = options.shared.results ?? EvalOptions.defaultResults
    return options
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval compare <A> <B> [--set dev|golden|templates] [--fixtures <root>] [--results <dir>] [--env <file>] [--runs <n>] [--filter kind=<k>,lang=<l>,cond=<c>] [--sample <n>] [--no-judge] [--inference openai|opencode-go] [--transcription live|replay|reference] [--judge-model <id>], [--spoken-language en|vi], where A and B are `current` or key=value pairs of transcription (openai|apple), extraction (openai|apple), extraction-model, reasoning-effort, extraction-prompt (3|4), template (a built-in Template's ID), keywords (on|off) and language-hint (on|off)"
    }
  }

  func options(of side: Side) -> EvalOptions {
    (side == .a ? a : b).apply(to: shared)
  }
}

/// What a comparison leaves under Eval/Results: both systems' runs and the
/// paired comparison, as JSON and as a Markdown report. A golden comparison
/// holds aggregates only: no fixture name, transcript or Item (ADR-0008); a
/// dev one keeps the dev detail of each run, in `Eval/Results/dev`.
public struct ComparisonRecord: Codable, Hashable, Sendable {
  public let date: Date
  /// The two systems as written on the command line.
  public let systems: [String]
  public let a: RunRecord
  public let b: RunRecord
  public let comparison: Comparison

  /// `<set>-compare-<UTC time>`.
  public var baseName: String {
    "\(a.set)-compare-" + a.baseName.dropFirst("\(a.set)-".count)
  }

  public var fileName: String { "\(baseName).json" }

  @discardableResult
  public func write(under results: URL) throws -> URL {
    let folder = a.folder(under: results)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let file = folder.appending(path: fileName)
    try encoder.encode(self).write(to: file, options: .atomic)
    try Data(markdown.utf8).write(to: folder.appending(path: "\(baseName).md"), options: .atomic)
    return file
  }
}

/// `eval compare`: runs two systems over the same fixtures, `runs` times
/// each, and compares the headline metrics with a paired bootstrap over
/// fixtures (ADR-0009). A winner is named only when the interval of the
/// difference excludes zero. One judge, calibrated first, judges both
/// systems, so a pair both produce gets the same verdict.
public struct CompareCommand: Sendable {
  public let options: CompareOptions
  let now: @Sendable () -> Date

  public init(
    options: CompareOptions, now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.options = options
    self.now = now
  }

  /// Runs and returns the exit code: 0 when every fixture scored, 1 when
  /// some failed, 2 when the comparison could not start. `makeEngine` builds
  /// the Engine for a system's configuration; it is not called unless the set
  /// can run, nor `makeJudge` when the judge is off. A golden comparison
  /// refuses a judge below the calibration gate before any fixture runs.
  public func run(
    makeEngine: (ModelConfiguration) throws -> any Engine,
    makeJudge: () throws -> any Judge,
    print: (String) -> Void,
    fail: (String) -> Void
  ) async -> Int32 {
    let shared = options.shared
    do {
      let sides = [options.options(of: .a), options.options(of: .b)]
      let configurations = try sides.map { try $0.configuration() }
      let evaluations = zip(sides, configurations).map { side, configuration in
        Evaluation(
          fixtures: shared.fixtures, configuration: configuration, keywords: side.keywords,
          runs: shared.runs, filter: shared.filter, sample: shared.sample,
          builtInTemplate: side.template, transcription: shared.transcription)
      }
      let count: Int
      do {
        count = try evaluations[0].fixtureNames().count
      } catch is NoFixtures {
        fail(
          "eval compare: no fixtures (folders with a gold.json or variant.json) in \(shared.fixtures.path())"
        )
        return 2
      }
      if shared.fixtureSet == .golden {
        let unreviewed = try evaluations[0].unreviewedFixtureCount()
        guard unreviewed == 0 else {
          fail(
            "eval compare: \(unreviewed) of \(count) gold Notes in the golden set are not reviewed (\"reviewed\": false)"
          )
          return 2
        }
      }
      let judge = shared.judge ? try makeJudge() : nil
      if let judge, let refusal = Self.judgeRefusal(judge.model, configurations: configurations) {
        fail("eval compare: \(refusal)")
        return 2
      }
      var calibration: Calibration?
      if let judge {
        let calibrated = try await CalibrationSplit.heldOut.calibrate(judge)
        EvalCommand.calibrationLines(calibrated).forEach(print)
        if shared.fixtureSet == .golden && !calibrated.agreement.passesGate {
          fail("eval compare: " + EvalCommand.gateMessage(calibrated.agreement, model: judge.model))
          return 2
        }
        calibration = calibrated
      }
      var reports: [EvalReport] = []
      for (evaluation, configuration) in zip(evaluations, configurations) {
        reports.append(try await evaluation.run(try makeEngine(configuration), judge: judge))
      }
      let comparison = try reports[0].compare(to: reports[1])
      printComparison(comparison, fixtures: count, print)
      var judgeRecord: JudgeRecord?
      if let judge, let calibration {
        let cost = ModelConfiguration.judge.cost(of: await judge.tokens())
        print(
          "Judge cost          \(EvalCommand.dollars(cost))  (\(judge.model): calibration, matching and questions, both systems)"
        )
        judgeRecord = JudgeRecord(model: judge.model, calibration: calibration, cost: cost)
      }
      if shared.fixtureSet.isTunable || judgeRecord != nil {
        let date = now()
        let records = (0..<2).map { index in
          RunRecord(
            date: date, set: shared.fixtureSet,
            description: RunDescription(
              engine: sides[index].stages.name, configuration: configurations[index],
              keywords: sides[index].keywords, runs: shared.runs, template: sides[index].template,
              inference: shared.inferenceName, transcription: shared.transcription,
              spokenLanguage: shared.spokenLanguage),
            report: reports[index], judge: judgeRecord)
        }
        let record = ComparisonRecord(
          date: date, systems: [options.a.text, options.b.text], a: records[0], b: records[1],
          comparison: comparison)
        if let results = shared.results {
          let file = try record.write(under: results)
          print(
            "Recorded \(file.lastPathComponent) and its Markdown report in \(records[0].folder(under: results).path())"
          )
        }
      }
      return reports.allSatisfy { $0.failures == 0 } ? 0 : 1
    } catch {
      fail("eval compare: \(error)")
      return 2
    }
  }

  /// Why `model` may not judge a comparison of `configurations`: two systems on
  /// different extraction models, one of which is the judge, would be judged
  /// by one of the systems (ADR-0009). `nil` when it may.
  static func judgeRefusal(_ model: String, configurations: [ModelConfiguration]) -> String? {
    let extractors = Set(
      configurations.flatMap { [$0.memoExtraction?.id, $0.longExtraction?.id] }.compactMap { $0 })
    guard extractors.count > 1, extractors.contains(model) else { return nil }
    return
      "the judge \(model) is one of the compared extraction models (\(extractors.sorted().joined(separator: ", "))); a comparison across extraction models needs a judge that is none of the compared models (--judge-model, or --no-judge)"
  }

  private func printComparison(
    _ comparison: Comparison, fixtures: Int, _ print: (String) -> Void
  ) {
    let shared = options.shared
    print("A: \(options.a.text)")
    print("B: \(options.b.text)")
    print(
      "Set: \(shared.fixtureSet.rawValue) (\(fixtures) fixtures, \(comparison.fixtures) paired), \(comparison.runsA) runs each, paired bootstrap of \(comparison.bootstrap) resamples over fixtures\n"
    )
    let header = [
      "Metric".padding(toLength: 20, withPad: " ", startingAt: 0),
      "A".padding(toLength: 9, withPad: " ", startingAt: 0),
      "B".padding(toLength: 9, withPad: " ", startingAt: 0),
      "B - A".padding(toLength: 9, withPad: " ", startingAt: 0),
      "95% CI of B - A".padding(toLength: 22, withPad: " ", startingAt: 0),
      "Min detectable".padding(toLength: 16, withPad: " ", startingAt: 0), "Verdict",
    ].joined()
    print(header)
    for row in comparison.comparisons {
      let metric = row.metric
      func format(_ value: Double) -> String { EvalCommand.format(value, of: metric) }
      func signed(_ value: Double) -> String { (value >= 0 ? "+" : "") + format(value) }
      let interval = "[\(signed(row.interval.low)), \(signed(row.interval.high))]"
      let verdict =
        switch row.verdict {
        case .better(.a): "A better"
        case .better(.b): "B better"
        case .noDetectableDifference: "no detectable difference"
        case .runsLost: "no winner: runs lost"
        }
      print(
        [
          metric.label.padding(toLength: 20, withPad: " ", startingAt: 0),
          format(row.a).padding(toLength: 9, withPad: " ", startingAt: 0),
          format(row.b).padding(toLength: 9, withPad: " ", startingAt: 0),
          signed(row.difference).padding(toLength: 9, withPad: " ", startingAt: 0),
          interval.padding(toLength: 22, withPad: " ", startingAt: 0),
          format(row.minimumDetectableDifference).padding(
            toLength: 16, withPad: " ", startingAt: 0),
          verdict,
        ].joined())
    }
    if !comparison.lostRunLines.isEmpty {
      print(
        "\nNo winner is named: \(comparison.lostRunLines.joined(separator: ", ")). Run again when every fixture runs."
      )
    }
    print(
      "\nA winner is named only when the interval of B - A excludes zero and neither system lost a fixture run. Min detectable is the smallest difference these \(comparison.fixtures) fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs."
    )
  }
}
