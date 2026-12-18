import EngineKit
import Foundation
import NoteKit

/// What a run used, so a number can be traced to the Engine, models and
/// prompt versions that produced it.
public struct RunDescription: Codable, Hashable, Sendable {
  public let engine: String
  public let transcriptionModel: String
  public let memoExtractionModel: String?
  public let longExtractionModel: String?
  /// The extraction `reasoning.effort`, or `nil` for the model's default.
  public let extractionReasoningEffort: String?
  public let languages: [String]
  /// Prompt IDs, `name.vversion`.
  public let prompts: [String]
  public let keywords: Bool
  public let runs: Int
  /// Where the text-model calls went: `openai` or `opencode-go`.
  public let inference: String
  /// What the Engine extracted from: its own transcription (`live`), the
  /// cassettes' (`replay`), or the reference transcript (`reference`).
  public let transcription: TranscriptionSource
  /// The built-in Template every fixture was written with, `nil` for Default
  /// or a set whose fixtures carry their own.
  public let template: String?

  public init(
    engine: String, configuration: ModelConfiguration, keywords: Bool, runs: Int,
    template: TemplateID? = nil, inference: String = Inference.openai.rawValue,
    transcription: TranscriptionSource = .live, spokenLanguage: SpokenLanguage? = nil
  ) {
    self.engine = engine
    transcriptionModel = configuration.transcription.id
    memoExtractionModel = configuration.memoExtraction?.id
    longExtractionModel = configuration.longExtraction?.id
    extractionReasoningEffort = configuration.extractionReasoningEffort?.rawValue
    // Without a named language the Apple Engine transcribes each fixture in
    // its own.
    languages =
      configuration.transcriptionEngine == .apple
      ? (spokenLanguage.map { [$0] } ?? SpokenLanguage.allCases).map(\.rawValue)
      : configuration.transcriptionLanguages
    let writing =
      configuration.writingEngine == .apple
      ? [Prompt.appleNoteExtraction.id, Prompt.appleNoteMerge.id]
      : [configuration.extractionPrompt.id]
    prompts =
      writing
      + (configuration.transcriptionEngine == .openAI ? [Prompt.transcriptionContext.id] : [])
    self.keywords = keywords
    self.runs = runs
    self.inference = inference
    self.transcription = transcription
    self.template = template?.rawValue
  }
}

/// The judge a run used and how it did on the calibration set.
public struct JudgeRecord: Codable, Hashable, Sendable {
  public let model: String
  public let prompts: [String]
  /// The held-out split the calibration ran on.
  public let calibrationSet: String
  public let calibration: Agreement
  /// Accuracy and kappa with intervals, in total and per task, language
  /// and change.
  public let estimates: [AgreementEstimate]
  /// What every verdict of the run cost, calibration included.
  public let cost: Decimal

  public init(model: String, calibration: Calibration, cost: Decimal) {
    self.model = model
    prompts = JudgePrompt.allCases.map(\.rawValue)
    calibrationSet = calibration.split.rawValue
    self.calibration = calibration.agreement
    estimates = calibration.estimates()
    self.cost = cost
  }
}

/// The result of one run, written as JSON next to a Markdown report of the
/// same numbers: the headline, the stages, breakdowns, operations and the
/// judge's calibration (ADR-0009).
///
/// A golden record lives under Eval/Results in the public repository so a
/// decision can cite it. It holds aggregates only: every `Metric` per kind
/// and in total, models, prompt versions, cost, and how many fixtures of each
/// kind and language mix ran. No fixture name, transcript, Item or vocabulary
/// (ADR-0008). A dev record adds `detail`: breakdowns by language and
/// condition, the worst fixtures with what went wrong, and a line per fixture,
/// for tuning.
public struct RunRecord: Codable, Hashable, Sendable {
  /// Each `Metric` that applies, keyed by its raw value.
  public typealias Scores = [String: RunSpread]

  /// `dev` or `golden`.
  public let set: String
  public let date: Date
  public let description: RunDescription
  public let fixtures: Int
  /// Fixtures per kind and language mix, keyed `<kind>/<language>`.
  public let fixturesByKindAndLanguage: [String: Int]
  public let scored: Int
  public let failed: Int
  /// Scores by kind of fixture (`memo`, `meeting`, `lecture`).
  public let groups: [String: Scores]
  public let aggregate: Scores
  /// The aggregate with its 95% bootstrap interval over fixtures.
  public let estimates: [String: MetricEstimate]
  public let stages: Stages
  public let operations: Operations
  /// What every run spent, or `nil` when a model's price is unknown.
  public let cost: Decimal?
  public let meanCostPerFixture: Decimal?
  public let costPerRecordingHour: Decimal?
  public let meanSecondsPerFixture: Double
  /// `nil` when the run had no judge (`--no-judge`).
  public let judge: JudgeRecord?
  /// What the run paid OpenAI and what its caches saved; `nil` when no
  /// OpenAI call was counted.
  public let spend: CostSummary?
  /// Dev runs only.
  public let detail: DevDetail?

  public init(
    date: Date, set: FixtureSet, description: RunDescription, report: EvalReport,
    judge: JudgeRecord?, spend: CostSummary? = nil
  ) {
    self.date = date
    self.spend = spend
    self.set = set.rawValue
    self.description = description
    self.judge = judge
    fixtures = report.runs.first?.results.count ?? 0
    fixturesByKindAndLanguage = report.runs.first?.fixturesByKindAndLanguage ?? [:]
    scored = report.scored
    failed = report.failures
    groups = Dictionary(
      uniqueKeysWithValues: report.groups.map { group in
        (group, Self.scores(report, group: group))
      })
    aggregate = Self.scores(report, group: nil)
    estimates = Dictionary(
      uniqueKeysWithValues: report.estimates().map { ($0.key.rawValue, $0.value) })
    stages = Stages(report)
    operations = Operations(report, judgeCost: judge?.cost)
    cost = report.totalCost
    meanCostPerFixture = report.meanCostPerFixture
    costPerRecordingHour = report.costPerRecordingHour
    meanSecondsPerFixture = report.meanSecondsPerFixture
    detail = set.isTunable ? DevDetail(report) : nil
  }

  private static func scores(_ report: EvalReport, group: String?) -> Scores {
    var scores: Scores = [:]
    for metric in Metric.allCases {
      scores[metric.rawValue] = report.spread(of: metric, group: group)
    }
    return scores
  }

  /// The file name without its extension: `<set>-<UTC time>`.
  public var baseName: String {
    let format = Date.ISO8601FormatStyle(timeZone: .gmt)
      .year().month().day().time(includingFractionalSeconds: false)
      .dateSeparator(.omitted).timeSeparator(.omitted)
    return "\(set)-\(date.formatted(format))Z"
  }

  /// The JSON file name: `<set>-<UTC time>.json`.
  public var fileName: String { "\(baseName).json" }

  /// Where this run's files go under `results`: a golden run's directly
  /// there, to be committed; a dev run's in `dev`, which is not.
  public func folder(under results: URL) -> URL {
    FixtureSet(rawValue: set)?.isTunable == true
      ? results.appending(path: "dev", directoryHint: .isDirectory) : results
  }

  /// Writes the JSON record and the Markdown report into `folder(under:)`,
  /// creating it, and returns the JSON file.
  @discardableResult
  public func write(under results: URL) throws -> URL {
    let folder = folder(under: results)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let file = folder.appending(path: fileName)
    try encoder.encode(self).write(to: file, options: .atomic)
    try Data(markdown.utf8).write(
      to: folder.appending(path: "\(baseName).md"), options: .atomic)
    return file
  }
}
