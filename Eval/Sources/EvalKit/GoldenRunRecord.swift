import EngineKit
import Foundation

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

  public init(engine: String, configuration: ModelConfiguration, keywords: Bool, runs: Int) {
    self.engine = engine
    transcriptionModel = configuration.transcription.id
    memoExtractionModel = configuration.memoExtraction?.id
    longExtractionModel = configuration.longExtraction?.id
    extractionReasoningEffort = configuration.extractionReasoningEffort?.rawValue
    languages = OpenAIEngine.languages
    prompts = [Prompt.noteExtraction.id, Prompt.transcriptionContext.id]
    self.keywords = keywords
    self.runs = runs
  }
}

/// The judge a golden run used and how it did on the calibration set.
public struct JudgeRecord: Codable, Hashable, Sendable {
  public let model: String
  public let prompts: [String]
  /// The held-out split the gate ran on.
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

/// The result of one golden run, kept under Eval/Results in the public
/// repository so a decision can cite it. It holds aggregates only: every
/// headline `Metric` per kind and in total, models, prompt versions, cost,
/// and how many fixtures of each kind and language mix ran. No fixture name,
/// transcript, Item or vocabulary (ADR-0008).
public struct GoldenRunRecord: Codable, Hashable, Sendable {
  /// Each `Metric` that applies, keyed by its raw value.
  public typealias Scores = [String: RunSpread]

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
  /// What every run spent, or `nil` when a model's price is unknown.
  public let cost: Decimal?
  public let meanCostPerFixture: Decimal?
  public let costPerRecordingHour: Decimal?
  public let meanSecondsPerFixture: Double
  public let judge: JudgeRecord

  public init(date: Date, description: RunDescription, report: EvalReport, judge: JudgeRecord) {
    self.date = date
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
    cost = report.totalCost
    meanCostPerFixture = report.meanCostPerFixture
    costPerRecordingHour = report.costPerRecordingHour
    meanSecondsPerFixture = report.meanSecondsPerFixture
  }

  private static func scores(_ report: EvalReport, group: String?) -> Scores {
    var scores: Scores = [:]
    for metric in Metric.allCases {
      scores[metric.rawValue] = report.spread(of: metric, group: group)
    }
    return scores
  }

  /// The file name: `golden-<UTC time>.json`.
  public var fileName: String {
    let format = Date.ISO8601FormatStyle(timeZone: .gmt)
      .year().month().day().time(includingFractionalSeconds: false)
      .dateSeparator(.omitted).timeSeparator(.omitted)
    return "golden-\(date.formatted(format))Z.json"
  }

  /// Writes the record into `folder`, creating it, and returns the file.
  public func write(to folder: URL) throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let file = folder.appending(path: fileName)
    try encoder.encode(self).write(to: file, options: .atomic)
    return file
  }
}
