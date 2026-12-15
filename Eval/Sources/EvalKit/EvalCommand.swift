import EngineKit
import Foundation

/// One `eval` run: checks the chosen set has fixtures, builds the Engine,
/// runs, prints, and for a golden run writes its record.
///
/// A dev run prints each fixture with its numbers (and with `--show-items`
/// its transcript and Items) so a prompt can be tuned. A golden run prints
/// scores per kind of fixture and in total only, so it cannot feed a prompt
/// edit (ADR-0008).
public struct EvalCommand: Sendable {
  public let options: EvalOptions
  public let configuration: ModelConfiguration
  let description: RunDescription
  let now: @Sendable () -> Date

  public init(
    options: EvalOptions, engine: String, configuration: ModelConfiguration,
    now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.options = options
    self.configuration = configuration
    self.now = now
    description = RunDescription(
      engine: engine, configuration: configuration, keywords: options.keywords, runs: options.runs)
  }

  /// Runs and returns the exit code: 0 when every fixture scored, 1 when
  /// some failed, 2 when the run could not start (an empty or unreviewed
  /// set, no key, a golden run whose judge fails calibration).
  /// `makeEngine` is not called unless the set can run, nor `makeJudge`
  /// when the judge is off. The judge is calibrated before any fixture runs.
  public func run(
    makeEngine: () throws -> any EvaluatedEngine,
    makeJudge: () throws -> any Judge,
    print: (String) -> Void,
    fail: (String) -> Void
  ) async -> Int32 {
    let fixtures = options.fixtures
    let evaluation = Evaluation(
      fixtures: fixtures, configuration: configuration, keywords: options.keywords,
      runs: options.runs, filter: options.filter, sample: options.sample)
    do {
      let count: Int
      do {
        count = try evaluation.fixtureNames().count
      } catch is NoFixtures {
        fail(emptyMessage(fixtures))
        return 2
      }
      if options.fixtureSet == .golden {
        let unreviewed = try evaluation.unreviewedFixtureCount()
        guard unreviewed == 0 else {
          fail(unreviewedMessage(unreviewed, of: count))
          return 2
        }
      }
      let engine = try makeEngine()
      let judge = options.judge ? try makeJudge() : nil
      printHeader(fixtures: count, folder: fixtures, judge: judge, print)
      var calibration: Calibration?
      if let judge {
        let calibrated = try await CalibrationSet.bundled().calibrate(judge)
        printCalibration(calibrated, print)
        if options.fixtureSet == .golden && !calibrated.agreement.passesGate {
          fail(gateMessage(calibrated.agreement, model: judge.model))
          return 2
        }
        calibration = calibrated
      }
      let report = try await evaluation.run(engine, judge: judge)
      switch options.fixtureSet {
      case .dev: printDev(report, print)
      case .golden: printGolden(report, print)
      }
      printSummary(report, print)
      var judgeCost: Decimal?
      if let judge {
        let cost = OpenAIJudge.cost(of: await judge.tokens())
        print(
          "Judge cost          \(Self.dollars(cost))  (\(judge.model): calibration, matching and questions)"
        )
        judgeCost = cost
      }
      if options.fixtureSet == .golden, let judge, let calibration, let judgeCost {
        let record = GoldenRunRecord(
          date: now(), description: description, report: report,
          judge: JudgeRecord(
            model: judge.model, calibration: calibration.agreement, cost: judgeCost))
        let file = try record.write(to: options.results)
        print("Recorded \(file.lastPathComponent) in \(options.results.path())")
      }
      return report.failures == 0 ? 0 : 1
    } catch {
      fail("eval: \(error)")
      return 2
    }
  }

  private func emptyMessage(_ fixtures: URL) -> String {
    switch options.fixtureSet {
    case .dev:
      "eval: the dev set is empty: no fixture folder with a gold.json in \(fixtures.path())"
    case .golden:
      "eval: the golden set is empty: no fixture folder with a gold.json in \(fixtures.path()). It holds real recordings with human-reviewed gold Notes (#9, ADR-0008)"
    }
  }

  /// Names no fixture: a golden fixture stays unnamed in every output.
  private func unreviewedMessage(_ unreviewed: Int, of count: Int) -> String {
    "eval: \(unreviewed) of \(count) gold Notes in the golden set are not reviewed (\"reviewed\": false). A golden run scores against human-reviewed gold Notes only: check each drafted Item against its Recording, then set \"reviewed\": true (#9)"
  }

  private func gateMessage(_ agreement: Agreement, model: String) -> String {
    "eval: the judge \(model) agrees with \(Self.percent(agreement.accuracy)) of the calibration pairs, kappa \(String(format: "%.3f", agreement.kappa)); a golden run needs at least \(Self.percent(Agreement.minimumAccuracy)) and \(String(format: "%.1f", Agreement.minimumKappa)) (ADR-0009). Fix the judge prompt on the calibration set, or choose another judge model."
  }

  /// The judge's agreement with the calibration set, every run.
  private func printCalibration(_ calibration: Calibration, _ print: (String) -> Void) {
    let agreement = calibration.agreement
    print(
      "Judge calibration   \(agreement.pairs) pairs (\(CalibrationSet.fileName)): accuracy \(Self.percent(agreement.accuracy)), kappa \(String(format: "%.3f", agreement.kappa)), golden gate \(agreement.passesGate ? "passed" : "FAILED")"
    )
    let changes = CalibrationSet.Change.allCases.compactMap { change in
      calibration.agreementByChange[change.rawValue].map {
        "\(change.rawValue) \($0.bothPass + $0.bothFail)/\($0.pairs)"
      }
    }
    print("  agreed by change: \(changes.joined(separator: ", "))")
    if options.showItems {
      for outcome in calibration.disagreements {
        print(
          "  DISAGREES [\(outcome.task.rawValue), \(outcome.change.rawValue)] \(outcome.first) | \(outcome.second.replacingOccurrences(of: "\n", with: " / ")) | judge: \(outcome.verdict.pass ? "pass" : "fail"), \(outcome.verdict.reason)"
        )
      }
    }
    print("")
  }

  private func printHeader(
    fixtures: Int, folder: URL, judge: (any Judge)?, _ print: (String) -> Void
  ) {
    print("Engine: \(description.engine)")
    print(
      "  transcription \(description.transcriptionModel), languages \(description.languages.joined(separator: "+")), keywords \(description.keywords ? "on" : "off")"
    )
    print("  memo extraction \(description.memoExtractionModel ?? "none")")
    print("  long extraction \(description.longExtractionModel ?? "none")")
    print("  reasoning effort \(description.extractionReasoningEffort ?? "default")")
    print("  prompts \(description.prompts.joined(separator: ", "))")
    if let judge {
      print(
        "  judge \(judge.model), prompts \(JudgePrompt.allCases.map(\.rawValue).joined(separator: ", "))"
      )
    } else {
      print("  judge off: Items match by the keyword rule, no question check")
    }
    switch options.fixtureSet {
    case .dev:
      let narrowed = [
        options.filter == .all ? nil : "filtered", options.sample.map { "sampled \($0)" },
      ].compactMap { $0 }
      print(
        "Set: dev (\(fixtures) fixtures\(narrowed.isEmpty ? "" : ", " + narrowed.joined(separator: ", ")))"
      )
      print("Fixtures: \(folder.path())\n")
    case .golden:
      print("Set: golden (\(fixtures) fixtures)\n")
    }
  }

  private func printDev(_ report: EvalReport, _ print: (String) -> Void) {
    for (index, run) in report.runs.enumerated() {
      if options.runs > 1 { print("Run \(index + 1) of \(options.runs)") }
      for result in run.results {
        let elapsed = result.elapsed.formatted(
          .units(allowed: [.seconds], fractionalPart: .show(length: 1)))
        switch result.outcome {
        case .failed(let error):
          print("\(result.name)  FAILED  \(error)  (\(elapsed))")
        case .scored(let scored):
          print("\(result.name)  \(Self.summary(of: scored))  (\(elapsed))")
          if options.showItems { printItems(scored, print) }
        }
      }
      print("")
    }
    printGroups(report, print)
  }

  /// One fixture's numbers on one line.
  static func summary(of scored: FixtureResult.Scored) -> String {
    let score = scored.score
    let transcription = score.transcription
    let rates = [
      transcription.wordErrorRate.map { "WER \(percent($0))" },
      transcription.syllableErrorRate.map { "SyER \(percent($0))" },
      transcription.foldedSyllableErrorRate.map { "folded \(percent($0))" },
    ].compactMap { $0 }.joined(separator: " ")
    let endToEnd = score.endToEnd
    let commitments = endToEnd.counts(of: .commitment)
    let tokens = scored.usage.tokensByModel.map { id, tokens in
      "\(id) in \(tokens.input) (cached \(tokens.cachedInput)) out \(tokens.output)"
    }.joined(separator: ", ")
    return [
      "mode \(scored.draft.mode.rawValue)",
      rates,
      "entities \(transcription.entitiesFound)/\(transcription.entities)",
      "F1 \(percent(endToEnd.total.f1)) (ref \(percent(score.onReference.total.f1)))",
      "Commitments \(commitments.truePositives)/\(commitments.truePositives + commitments.falseNegatives)",
      "errors \(endToEnd.criticalErrors) critical \(endToEnd.majorErrors) major \(endToEnd.minorErrors) minor",
      "unsupported \(endToEnd.grounding.unsupported)/\(endToEnd.grounding.items)",
      "checks \(endToEnd.note.passes ? "pass" : "FAIL")",
      "audio \(String(format: "%.1f", scored.usage.audioSeconds)) s",
      tokens,
      "cost \(dollars(scored.cost))",
    ].filter { !$0.isEmpty }.joined(separator: "  ")
  }

  /// The transcripts, both Notes' Items with their errors, and what was
  /// missed: dev only, for tuning.
  private func printItems(_ scored: FixtureResult.Scored, _ print: (String) -> Void) {
    for segment in scored.draft.segments {
      print("    transcript [\(segment.id)] \(segment.text)")
    }
    if !scored.score.transcription.missedEntities.isEmpty {
      print(
        "    missed entities: \(scored.score.transcription.missedEntities.joined(separator: ", "))")
    }
    for (label, draft, score) in [
      ("end to end", scored.draft, scored.score.endToEnd),
      ("on reference", scored.referenceDraft, scored.score.onReference),
    ] {
      print("  Note \(label): \(draft.title)")
      let checks = score.note
      if !checks.passes {
        print(
          "    checks: title \(checks.titleCharacters) chars, \(checks.wristTextsOverLimit) wrist texts over limit, language \(checks.language.rawValue) (expected \(checks.expectedLanguage.rawValue)), \(checks.invalidCitations) bad citations"
        )
      }
      let transcript = draft.segments.map(\.text).joined(separator: "\n")
      for (index, item) in draft.items.enumerated() {
        var flags = score.errors.filter { $0.predicted == index }.map {
          " \($0.kind.rawValue.uppercased())"
        }.joined()
        if !Grounding.quoteFound(item.quote, in: transcript) {
          flags += " QUOTE NOT FOUND (\(item.quote))"
        }
        let claims = Grounding.unsupportedClaims(in: item.text, transcript: transcript)
        if !claims.isEmpty { flags += " UNSUPPORTED \(claims.joined(separator: ", "))" }
        let matched = score.matches.contains { $0.predicted == index } ? "" : " UNMATCHED"
        print(
          "    \(item.kind.rawValue) [\(item.owner) \(item.confidence) due \(String(describing: item.due)) at \(item.evidence.timestampMilliseconds) ms]\(matched)\(flags): \(item.text)"
        )
      }
      let matchedGold = Set(score.matches.map(\.gold))
      for (index, goldItem) in scored.gold.items.enumerated() where !matchedGold.contains(index) {
        print("    MISSED \(goldItem.kind.rawValue): \(goldItem.text)")
      }
    }
  }

  private func printGolden(_ report: EvalReport, _ print: (String) -> Void) {
    printGroups(report, print)
  }

  private func printGroups(_ report: EvalReport, _ print: (String) -> Void) {
    for group in report.groups {
      print("\(group):")
      for metric in Metric.allCases {
        guard let spread = report.spread(of: metric, group: group) else { continue }
        print("  \(Self.line(metric, spread))")
      }
    }
    print("")
  }

  private func printSummary(_ report: EvalReport, _ print: (String) -> Void) {
    for metric in Metric.allCases {
      guard let spread = report.spread(of: metric) else { continue }
      print(Self.line(metric, spread))
    }
    print(
      "\("Per fixture".padding(toLength: 20, withPad: " ", startingAt: 0))cost \(Self.dollars(report.meanCostPerFixture))  latency \(String(format: "%.1f", report.meanSecondsPerFixture)) s"
    )
    print(
      "\("Per Recording hour".padding(toLength: 20, withPad: " ", startingAt: 0))cost \(Self.dollars(report.costPerRecordingHour))"
    )
    print(
      "Cost                \(Self.dollars(report.totalCost))  (\(options.runs) \(options.runs == 1 ? "run" : "runs"), \(report.scored) scored, \(report.failures) failed, reference extractions included)"
    )
    print("Runtime             \(Self.minutes(report.totalSeconds))")
  }

  static func minutes(_ seconds: Double) -> String {
    String(format: "%.1f min", seconds / 60)
  }

  static func percent(_ value: Double) -> String {
    String(format: "%.1f%%", value * 100)
  }

  static func line(_ metric: Metric, _ spread: RunSpread) -> String {
    let name = metric.label.padding(toLength: 20, withPad: " ", startingAt: 0)
    func format(_ value: Double) -> String {
      metric.isRate ? percent(value) : String(format: "%.1f", value)
    }
    let runs = spread.perRun.map(format).joined(separator: "  ")
    return "\(name)mean \(format(spread.mean))  worst \(format(spread.worst))  runs: \(runs)"
  }

  public static func dollars(_ value: Decimal?) -> String {
    guard let value else { return "unknown" }
    return "$" + String(format: "%.5f", NSDecimalNumber(decimal: value).doubleValue)
  }
}
