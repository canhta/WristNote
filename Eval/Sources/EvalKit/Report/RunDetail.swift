import Foundation

/// Precision, recall and F1 of one kind of Item, with the counts behind them.
public struct ItemRates: Codable, Hashable, Sendable {
  public let precision: Double
  public let recall: Double
  public let f1: Double
  public let truePositives: Int
  public let falsePositives: Int
  public let falseNegatives: Int

  init(_ counts: KindCounts) {
    precision = counts.precision
    recall = counts.recall
    f1 = counts.f1
    truePositives = counts.truePositives
    falsePositives = counts.falsePositives
    falseNegatives = counts.falseNegatives
  }
}

/// One extraction stage pooled over every fixture and run: Items per kind,
/// attribution, grounding, hard limits and errors by severity.
public struct ExtractionStage: Codable, Hashable, Sendable {
  /// Rates per kind, keyed by `ItemKind` raw value.
  public let kinds: [String: ItemRates]
  public let total: ItemRates
  public let ownerAccuracy: Double
  public let dueAccuracy: Double
  public let unsupportedRate: Double
  public let notesPassingChecks: Double?
  /// Errors per kind of error, keyed by `ItemErrorKind` raw value.
  public let errors: [String: Int]
  public let criticalErrors: Int
  public let majorErrors: Int
  public let minorErrors: Int

  init(_ totals: ExtractionTotals) {
    kinds = totals.kinds.mapValues(ItemRates.init)
    total = ItemRates(totals.total)
    ownerAccuracy = totals.owner.accuracy
    dueAccuracy = totals.due.accuracy
    unsupportedRate = totals.grounding.unsupportedRate
    notesPassingChecks =
      totals.notes == 0 ? nil : Double(totals.notesPassing) / Double(totals.notes)
    errors = totals.errors
    criticalErrors = totals.criticalErrors
    majorErrors = totals.errors(.major)
    minorErrors = totals.errors(.minor)
  }
}

/// The transcription stage pooled over every fixture and run.
public struct TranscriptionStage: Codable, Hashable, Sendable {
  public let wordErrorRate: Double?
  public let syllableErrorRate: Double?
  public let foldedSyllableErrorRate: Double?
  public let entityRecall: Double
  public let entities: Int
}

/// Every pipeline stage scored on its own, so an error can be traced: the
/// Engine's transcript, the Note extracted from the reference transcript (the
/// prompt and model alone) and the Note made from the audio (what the Wearer
/// gets). The gap between the two Notes is what transcription costs.
public struct Stages: Codable, Hashable, Sendable {
  public let transcription: TranscriptionStage
  public let onReference: ExtractionStage
  public let endToEnd: ExtractionStage
  /// Gold questions the Note answers, by the judge; `nil` with no judge.
  public let questionsAnswered: Double?
  /// The share of the sections a Template asked for that the Note has, and
  /// that it has and follows, by the judge; `nil` for a run with no Template
  /// variants.
  public let sectionsPresent: Double?
  public let templateAdherence: Double?
  /// What the Note's flags did with the fixtures' Marks; `nil` for a run
  /// whose fixtures have none.
  public let marks: MarkCounts?

  init(_ report: EvalReport) {
    let totals = RunTotals(report.runs.flatMap(\.scores))
    transcription = TranscriptionStage(
      wordErrorRate: totals.transcription.wordErrorRate,
      syllableErrorRate: totals.transcription.syllableErrorRate,
      foldedSyllableErrorRate: totals.transcription.foldedSyllableErrorRate,
      entityRecall: totals.transcription.entityRecall, entities: totals.transcription.entities)
    onReference = ExtractionStage(totals.onReference)
    endToEnd = ExtractionStage(totals.endToEnd)
    questionsAnswered = totals.faithfulness.rate
    sectionsPresent = totals.adherence.presentRate
    templateAdherence = totals.adherence.adheredRate
    marks = totals.marks.marks + totals.marks.quietMarks > 0 ? totals.marks : nil
  }

  /// What transcription cost the Item F1: the reference Note's minus the
  /// audio Note's.
  public var transcriptionGap: Double { onReference.total.f1 - endToEnd.total.f1 }
}

/// What running the Engine cost in time and failures.
public struct Operations: Codable, Hashable, Sendable {
  /// Seconds to make one Note from the audio, over every fixture of every run.
  public let latencyP50Seconds: Double
  public let latencyP95Seconds: Double
  public let totalSeconds: Double
  public let fixtureRuns: Int
  public let failedRuns: Int
  public let failureRate: Double
  /// Failures where the reply did not have the documented shape. Retries
  /// happen inside the Engine and are not counted.
  public let schemaFailureRate: Double
  /// What the judge cost, calibration included; `nil` with no judge.
  public let judgeCost: Decimal?

  init(_ report: EvalReport, judgeCost: Decimal?) {
    let results = report.runs.flatMap(\.results)
    let seconds = results.map(\.elapsed.seconds).sorted()
    latencyP50Seconds = seconds.isEmpty ? 0 : Bootstrap.quantile(0.5, of: seconds)
    latencyP95Seconds = seconds.isEmpty ? 0 : Bootstrap.quantile(0.95, of: seconds)
    totalSeconds = seconds.reduce(0, +)
    fixtureRuns = results.count
    failedRuns = results.filter { $0.scored == nil }.count
    failureRate = results.isEmpty ? 0 : Double(failedRuns) / Double(results.count)
    schemaFailureRate =
      results.isEmpty
      ? 0 : Double(results.filter(\.isSchemaFailure).count) / Double(results.count)
    self.judgeCost = judgeCost
  }
}

extension Duration {
  var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}

extension FixtureResult {
  /// The Engine failed because its reply did not have the documented shape.
  var isSchemaFailure: Bool {
    if case .failed(let error) = outcome { error.hasPrefix("malformedResponse") } else { false }
  }
}

/// One cell of a breakdown: how many fixtures are in it and each metric's mean
/// over the runs, pooled over the cell's fixtures.
public struct Cell: Codable, Hashable, Sendable {
  public let fixtures: Int
  /// Fixtures with at least one scored run.
  public let scored: Int
  /// Each `Metric` that applies, keyed by its raw value.
  public let values: [String: Double]

  init(_ report: EvalReport, where predicate: (FixtureResult) -> Bool) {
    let names = Set(report.runs.flatMap(\.results).filter(predicate).map(\.name))
    fixtures = names.count
    scored =
      Set(
        report.runs.flatMap(\.results).filter { predicate($0) && $0.scored != nil }.map(\.name)
      ).count
    var values: [String: Double] = [:]
    for metric in Metric.allCases {
      let perRun = report.runs.compactMap { run in
        metric.value(in: run.total(where: predicate))
      }
      if !perRun.isEmpty { values[metric.rawValue] = perRun.reduce(0, +) / Double(perRun.count) }
    }
    self.values = values
  }
}

/// A fixture the Engine got wrong, with what went wrong. Dev only.
public struct WorstFixture: Codable, Hashable, Sendable {
  public let name: String
  public let kind: String
  public let language: String
  public let condition: String
  /// The Engine's error when it failed on this fixture in any run.
  public let failure: String?
  /// Errors per run, end to end, by severity weight and the critical ones.
  public let weightedErrors: Double
  public let criticalErrors: Double
  public let itemF1: Double?
  public let wordErrorRate: Double?
  public let syllableErrorRate: Double?
  /// Missed and wrong Items of the worst run, one line each.
  public let differences: [String]
}

/// One fixture's numbers, averaged over the runs. Dev only.
public struct FixtureLine: Codable, Hashable, Sendable {
  public let name: String
  public let kind: String
  public let language: String
  public let condition: String
  public let recordingSeconds: Double
  public let failedRuns: Int
  public let seconds: Double
  public let criticalErrors: Double
  public let weightedErrors: Double
  public let itemF1: Double?
  public let wordErrorRate: Double?
  public let syllableErrorRate: Double?
  public let unsupportedItemRate: Double?
}

/// What only a dev run shows: fixtures, named, by their place in the
/// taxonomy, for tuning. A golden record never holds it (ADR-0008).
public struct DevDetail: Codable, Hashable, Sendable {
  /// By Mode: `memo`, `meeting`, `lecture`, `auto`.
  public let byKind: [String: Cell]
  /// By language mix: `en`, `accent`, `vi`, `mixed`.
  public let byLanguage: [String: Cell]
  /// By condition: `clean`, `noise`, ...
  public let byCondition: [String: Cell]
  public let worst: [WorstFixture]
  public let fixtureLines: [FixtureLine]

  /// How many fixtures `worst` lists.
  static let worstCount = 8

  init(_ report: EvalReport) {
    let results = report.runs.flatMap(\.results)
    func cells<Key: Hashable>(
      _ key: @escaping (FixtureResult) -> Key, _ name: (Key) -> String
    ) -> [String: Cell] {
      Dictionary(
        uniqueKeysWithValues: Set(results.map(key)).map { value in
          (name(value), Cell(report, where: { key($0) == value }))
        })
    }
    byKind = cells(\.mode) { $0.rawValue }
    byLanguage = cells(\.language) { $0.rawValue }
    byCondition = cells(\.condition) { $0.rawValue }

    let byName = Dictionary(grouping: results, by: \.name)
    let lines = byName.keys.sorted().compactMap { name in byName[name].map { Self.line($0) } }
    fixtureLines = lines
    let failures = Dictionary(
      uniqueKeysWithValues: byName.map { name, results in
        (
          name,
          results.compactMap { result -> String? in
            if case .failed(let error) = result.outcome { error } else { nil }
          }.first
        )
      })
    worst = Array(
      lines.filter { $0.failedRuns > 0 || $0.weightedErrors > 0 }
        .sorted {
          ($0.failedRuns, $0.weightedErrors, $1.name) > ($1.failedRuns, $1.weightedErrors, $0.name)
        }
        .prefix(Self.worstCount)
    ).map { line in
      let runs = byName[line.name] ?? []
      let worstRun = runs.compactMap(\.scored).max {
        $0.score.endToEnd.weightedErrors < $1.score.endToEnd.weightedErrors
      }
      let totals = RunTotals(runs.compactMap(\.scored?.score))
      return WorstFixture(
        name: line.name, kind: line.kind, language: line.language, condition: line.condition,
        failure: failures[line.name] ?? nil,
        weightedErrors: line.weightedErrors, criticalErrors: line.criticalErrors,
        itemF1: line.itemF1, wordErrorRate: totals.transcription.wordErrorRate,
        syllableErrorRate: totals.transcription.syllableErrorRate,
        differences: worstRun.map(Self.differences) ?? [])
    }
  }

  private static func line(_ results: [FixtureResult]) -> FixtureLine {
    let first = results[0]
    let scored = results.compactMap(\.scored)
    let totals = RunTotals(scored.map(\.score))
    let runs = Double(max(scored.count, 1))
    return FixtureLine(
      name: first.name, kind: first.mode.rawValue, language: first.language.rawValue,
      condition: first.condition.rawValue,
      recordingSeconds: scored.first?.score.recordingSeconds ?? 0,
      failedRuns: results.count - scored.count,
      seconds: results.map(\.elapsed.seconds).reduce(0, +) / Double(results.count),
      criticalErrors: Double(totals.endToEnd.criticalErrors) / runs,
      weightedErrors: Double(totals.endToEnd.weightedErrors) / runs,
      itemF1: scored.isEmpty ? nil : totals.endToEnd.total.f1,
      wordErrorRate: totals.transcription.wordErrorRate,
      syllableErrorRate: totals.transcription.syllableErrorRate,
      unsupportedItemRate: scored.isEmpty ? nil : totals.endToEnd.grounding.unsupportedRate)
  }

  /// How many lines of what went wrong one fixture lists.
  static let differenceCount = 10
  static let differenceWidth = 200

  /// The missed and wrong Items of one run, end to end, one line each.
  static func differences(_ scored: FixtureResult.Scored) -> [String] {
    let score = scored.score.endToEnd
    let gold = scored.gold
    let predicted = scored.draft.items
    var lines: [String] = []
    var explained: Set<Int> = []
    for error in score.errors {
      let made = error.predicted.map { predicted[$0] }
      let want = error.gold.map { gold.items[$0] }
      switch error.kind {
      case .falseCommitment:
        made.map { lines.append("FALSE COMMITMENT: \($0.text)") }
      case .missedCommitment: break
      case .commitmentOwnedByOther:
        made.map { lines.append("WRONG OWNER, not the Wearer's: \($0.text)") }
      case .forbiddenItem:
        if let made, let forbidden = error.forbidden {
          lines.append(
            "FORBIDDEN \(made.kind.rawValue) (\(gold.forbidden[forbidden].reason.rawValue)): \(made.text)"
          )
        }
      case .wrongDue:
        if let made, let want {
          lines.append(
            "WRONG DUE \(want.due.map { "gold \($0), " } ?? "")predicted \(made.due.map { String(describing: $0) } ?? "none"): \(made.text)"
          )
        }
      case .wrongKind:
        if let made, let want {
          lines.append("WRONG KIND, gold \(want.kind.rawValue): \(made.kind.rawValue) \(made.text)")
        }
      case .wristTextTooLong:
        made.map { lines.append("WRIST TEXT TOO LONG: \($0.text)") }
      case .quoteNotVerbatim:
        made.map { lines.append("QUOTE NOT VERBATIM: \($0.text)") }
      }
      if let index = error.predicted { explained.insert(index) }
    }
    let matchedGold = Set(score.matches.map(\.gold))
    for (index, item) in gold.items.enumerated() where !matchedGold.contains(index) {
      lines.append("MISSED \(item.kind.rawValue): \(item.text)")
    }
    let matchedPredicted = Set(score.matches.map(\.predicted))
    for (index, item) in predicted.enumerated()
    where !matchedPredicted.contains(index) && !explained.contains(index)
      && item.kind != .reviewQuestion
    {
      lines.append("EXTRA \(item.kind.rawValue): \(item.text)")
    }
    if !score.note.passes {
      lines.append(
        "NOTE CHECKS: title \(score.note.titleCharacters) chars, \(score.note.wristTextsOverLimit) wrist texts over the limit, language \(score.note.language.rawValue) (expected \(score.note.expectedLanguage.rawValue)), \(score.note.invalidCitations) bad citations"
      )
    }
    return lines.prefix(differenceCount).map {
      $0.count > differenceWidth ? String($0.prefix(differenceWidth)) + "…" : $0
    }
  }
}

extension RunReport {
  /// The pooled totals of the fixtures `predicate` picks.
  func total(where predicate: (FixtureResult) -> Bool) -> RunTotals {
    RunTotals(results.filter(predicate).compactMap(\.scored?.score))
  }
}
