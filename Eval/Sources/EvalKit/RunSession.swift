import EngineKit
import Foundation

/// What the commands that score fixtures (`eval`, `eval compare`, `eval
/// record`) do alike: turn options into what runs and what the record says
/// ran, admit the set, calibrate the judge, and make and write the record.
/// A command calls it in that order and keeps its own output.
struct RunSession: Sendable {
  /// The configuration and options one system runs with.
  struct System: Sendable {
    let configuration: ModelConfiguration
    let evaluation: Evaluation
    let description: RunDescription

    /// `engine` is the name the report gives the system.
    init(options: EvalOptions, engine: String, configuration: ModelConfiguration) {
      self.configuration = configuration
      evaluation = Evaluation(
        fixtures: options.fixtures, configuration: configuration, keywords: options.keywords,
        runs: options.runs, filter: options.filter, sample: options.sample,
        builtInTemplate: options.template, transcription: options.transcription)
      description = RunDescription(
        engine: engine, configuration: configuration, keywords: options.keywords,
        runs: options.runs, template: options.template, transcription: options.transcription,
        spokenLanguage: options.spokenLanguage)
    }
  }

  /// A judge and how it did on the held-out split.
  struct CalibratedJudge: Sendable {
    let judge: any Judge
    let calibration: Calibration

    /// The judge as a record keeps it, with what it has cost so far.
    func record() async -> JudgeRecord {
      JudgeRecord(model: judge.model, calibration: calibration, cost: await judge.cost())
    }
  }

  /// The gold Notes of a golden set that nobody has reviewed. Names no
  /// fixture: a golden fixture stays unnamed in every output.
  struct Unreviewed: Error, CustomStringConvertible {
    let unreviewed: Int
    let count: Int
    var description: String {
      "\(unreviewed) of \(count) gold Notes in the golden set are not reviewed (\"reviewed\": false)"
    }
  }

  /// A golden run refuses a judge below the calibration gate.
  struct JudgeBelowGate: Error, CustomStringConvertible {
    let model: String
    let agreement: Agreement
    var description: String {
      "the judge \(model) agrees with \(EvalCommand.percent(agreement.accuracy)) of the held-out calibration pairs, kappa \(String(format: "%.3f", agreement.kappa)); a golden run needs at least \(EvalCommand.percent(Agreement.minimumAccuracy)) and \(String(format: "%.1f", Agreement.minimumKappa)) (ADR-0009). Tune the judge prompt on the tuning split only (`eval calibrate --split tuning`), or choose another judge model."
    }
  }

  let set: FixtureSet
  let results: URL?

  init(options: EvalOptions) {
    set = options.fixtureSet
    results = options.results
  }

  /// How many fixtures run. Throws `NoFixtures` for an empty set and
  /// `Unreviewed` for a golden set not reviewed whole, so call it before an
  /// Engine or a judge is made.
  func admit(_ system: System) throws -> Int {
    let count = try system.evaluation.fixtureNames().count
    if set == .golden {
      let unreviewed = try system.evaluation.unreviewedFixtureCount()
      guard unreviewed == 0 else { throw Unreviewed(unreviewed: unreviewed, count: count) }
    }
    return count
  }

  /// Calibrates `judge` on the held-out split and prints how it did, before
  /// any fixture runs. Throws `JudgeBelowGate` on the golden set. `nil` when
  /// the judge is off.
  func calibrate(_ judge: (any Judge)?, print: (String) -> Void) async throws -> CalibratedJudge? {
    guard let judge else { return nil }
    let calibration = try await CalibrationSplit.heldOut.calibrate(judge)
    EvalCommand.calibrationLines(calibration).forEach(print)
    if set == .golden && !calibration.agreement.passesGate {
      throw JudgeBelowGate(model: judge.model, agreement: calibration.agreement)
    }
    return CalibratedJudge(judge: judge, calibration: calibration)
  }

  /// The record of one system's runs.
  func record(
    _ system: System, report: EvalReport, judge: JudgeRecord?, spend: CostSummary?, date: Date
  ) -> RunRecord {
    RunRecord(
      date: date, set: set, description: system.description, report: report, judge: judge,
      spend: spend)
  }

  /// Writes `record` under the results folder and prints where, after `verb`.
  /// Writes nothing when the run has no results folder.
  func write(_ record: some ResultRecord, verb: String = "Recorded", print: (String) -> Void) throws
  {
    guard let results else { return }
    let file = try record.write(under: results)
    print(
      "\(verb) \(file.lastPathComponent) and its Markdown report in \(record.folder(under: results).path())"
    )
  }
}
