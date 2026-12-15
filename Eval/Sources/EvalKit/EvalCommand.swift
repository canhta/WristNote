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
  /// set, no key). `makeEngine` is not called unless the set can run.
  public func run(
    makeEngine: () throws -> any Engine,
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
      printHeader(fixtures: count, folder: fixtures, print)
      let report = try await evaluation.run(engine)
      switch options.fixtureSet {
      case .dev: printDev(report, print)
      case .golden: printGolden(report, print)
      }
      printSummary(report, print)
      if options.fixtureSet == .golden {
        let record = GoldenRunRecord(date: now(), description: description, report: report)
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

  private func printHeader(fixtures: Int, folder: URL, _ print: (String) -> Void) {
    print("Engine: \(description.engine)")
    print(
      "  transcription \(description.transcriptionModel), languages \(description.languages.joined(separator: "+")), keywords \(description.keywords ? "on" : "off")"
    )
    print("  memo extraction \(description.memoExtractionModel ?? "none")")
    print("  long extraction \(description.longExtractionModel ?? "none")")
    print("  reasoning effort \(description.extractionReasoningEffort ?? "default")")
    print("  prompts \(description.prompts.joined(separator: ", "))")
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
        case .scored(let score, let draft, let verdicts, let usage, let cost):
          let tokens = usage.tokensByModel.map { id, tokens in
            "\(id) in \(tokens.input) (cached \(tokens.cachedInput)) out \(tokens.output)"
          }.joined(separator: ", ")
          print(
            "\(result.name)  mode \(draft.mode.rawValue)  Commitments \(score.recalledCommitments)/\(score.goldCommitments)  hallucinated \(score.hallucinatedItems)/\(score.predictedItems)  misattributed \(score.misattributedItems)/\(score.predictedItems)  audio \(String(format: "%.1f", usage.audioSeconds)) s  \(tokens)  cost \(Self.dollars(cost))  (\(elapsed))"
          )
          guard options.showItems else { continue }
          for segment in draft.segments {
            print("    transcript [\(segment.id)] \(segment.text)")
          }
          for (item, verdict) in zip(draft.items, verdicts) {
            let flag =
              switch verdict {
              case .correct: ""
              case .misattributed: " MISATTRIBUTED"
              case .hallucinated: " HALLUCINATED"
              }
            print(
              "    \(item.kind.rawValue) [\(item.owner) \(item.confidence) due \(String(describing: item.due)) at \(item.evidence.timestampMilliseconds) ms]\(flag): \(item.text)"
            )
          }
        }
      }
      print("")
    }
    printGroups(report, print)
  }

  private func printGolden(_ report: EvalReport, _ print: (String) -> Void) {
    printGroups(report, print)
  }

  private func printGroups(_ report: EvalReport, _ print: (String) -> Void) {
    for group in report.groups {
      print("\(group):")
      print("  \(Self.line("Commitment recall", report.commitmentRecall(group: group)))")
      print("  \(Self.line("Hallucinated", report.hallucinationRate(group: group)))")
      print("  \(Self.line("Misattributed", report.misattributionRate(group: group)))")
    }
    print("")
  }

  private func printSummary(_ report: EvalReport, _ print: (String) -> Void) {
    print(
      "\(Self.line("Commitment recall", report.commitmentRecall))  (target >= 90%, worst run is the one to trust)"
    )
    print("\(Self.line("Hallucinated Items", report.hallucinationRate))  (target <= 3%)")
    print("\(Self.line("Misattributed Items", report.misattributionRate))")
    print(
      "\("Per fixture".padding(toLength: 20, withPad: " ", startingAt: 0))cost \(Self.dollars(report.meanCostPerFixture))  latency \(String(format: "%.1f", report.meanSecondsPerFixture)) s"
    )
    print(
      "Cost                \(Self.dollars(report.totalCost))  (\(options.runs) \(options.runs == 1 ? "run" : "runs"), \(report.scored) scored, \(report.failures) failed)"
    )
    print("Runtime             \(Self.minutes(report.totalSeconds))")
  }

  static func minutes(_ seconds: Double) -> String {
    String(format: "%.1f min", seconds / 60)
  }

  static func percent(_ value: Double) -> String {
    String(format: "%.1f%%", value * 100)
  }

  static func line(_ label: String, _ spread: RunSpread) -> String {
    let name = label.padding(toLength: 20, withPad: " ", startingAt: 0)
    let runs = spread.perRun.map(percent).joined(separator: "  ")
    return "\(name)mean \(percent(spread.mean))  worst \(percent(spread.worst))  runs: \(runs)"
  }

  public static func dollars(_ value: Decimal?) -> String {
    guard let value else { return "unknown" }
    return "$" + String(format: "%.5f", NSDecimalNumber(decimal: value).doubleValue)
  }
}
