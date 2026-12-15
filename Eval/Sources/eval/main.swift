import EngineKit
import EvalKit
import Foundation

/// Scores the OpenAI Engine against the fixtures and prints Commitment recall,
/// hallucinated and misattributed Items, and cost. The key is read from the env file at runtime
/// and never printed.
///
///     swift run --package-path Eval eval [--fixtures Eval/Fixtures] [--env privates/.env]
///       [--runs 3] [--no-keywords] [--show-items]
///
/// Every fixture runs `--runs` times (default 1); the summary gives the mean
/// and the worst run of each number.
struct Options {
  var fixtures = URL(fileURLWithPath: "Eval/Fixtures")
  var envFile = URL(fileURLWithPath: "privates/.env")
  var keywords = true
  var showItems = false
  var runs = 1

  init(_ arguments: [String]) throws {
    var arguments = arguments[...]
    while let argument = arguments.popFirst() {
      switch argument {
      case "--fixtures":
        guard let path = arguments.popFirst() else { throw Usage() }
        fixtures = URL(fileURLWithPath: path)
      case "--env":
        guard let path = arguments.popFirst() else { throw Usage() }
        envFile = URL(fileURLWithPath: path)
      case "--runs":
        guard let count = arguments.popFirst().flatMap({ Int($0) }), count >= 1 else {
          throw Usage()
        }
        runs = count
      case "--no-keywords":
        keywords = false
      case "--show-items":
        showItems = true
      default:
        throw Usage()
      }
    }
  }

  struct Usage: Error, CustomStringConvertible {
    var description: String {
      "usage: eval [--fixtures <dir>] [--env <file>] [--runs <n>] [--no-keywords] [--show-items]"
    }
  }
}

func percent(_ value: Double) -> String {
  String(format: "%.1f%%", value * 100)
}

func line(_ label: String, _ spread: RunSpread) -> String {
  let name = label.padding(toLength: 20, withPad: " ", startingAt: 0)
  let runs = spread.perRun.map(percent).joined(separator: "  ")
  return "\(name)mean \(percent(spread.mean))  worst \(percent(spread.worst))  runs: \(runs)"
}

func dollars(_ value: Decimal?) -> String {
  guard let value else { return "unknown" }
  return "$" + String(format: "%.5f", NSDecimalNumber(decimal: value).doubleValue)
}

func run() async -> Int32 {
  do {
    let options = try Options(Array(CommandLine.arguments.dropFirst()))
    let configuration = ModelConfiguration.current
    let engine = OpenAIEngine(
      apiKey: try Secrets.openAIKey(envFile: options.envFile),
      configuration: configuration
    )
    print("Engine: OpenAI")
    print(
      "  transcription \(configuration.transcription.id), languages \(OpenAIEngine.languages.joined(separator: "+")), keywords \(options.keywords ? "on" : "off")"
    )
    print("  memo extraction \(configuration.memoExtraction?.id ?? "none")")
    print("  long extraction \(configuration.longExtraction?.id ?? "none")")
    print("  prompts \(Prompt.noteExtraction.id), \(Prompt.transcriptionContext.id)")
    print("Fixtures: \(options.fixtures.path())\n")

    let report = try await Evaluation(
      fixtures: options.fixtures, configuration: configuration, keywords: options.keywords,
      runs: options.runs
    ).run(engine)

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
            "\(result.name)  mode \(draft.mode.rawValue)  Commitments \(score.recalledCommitments)/\(score.goldCommitments)  hallucinated \(score.hallucinatedItems)/\(score.predictedItems)  misattributed \(score.misattributedItems)/\(score.predictedItems)  audio \(String(format: "%.1f", usage.audioSeconds)) s  \(tokens)  cost \(dollars(cost))  (\(elapsed))"
          )
          if options.showItems {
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
      }
      print("")
    }

    for group in report.groups {
      print("\(group):")
      print("  \(line("Commitment recall", report.commitmentRecall(group: group)))")
      print("  \(line("Hallucinated", report.hallucinationRate(group: group)))")
      print("  \(line("Misattributed", report.misattributionRate(group: group)))")
    }
    print("")
    print(
      "\(line("Commitment recall", report.commitmentRecall))  (target >= 90%, worst run is the one to trust)"
    )
    print("\(line("Hallucinated Items", report.hallucinationRate))  (target <= 3%)")
    print("\(line("Misattributed Items", report.misattributionRate))")
    print(
      "Cost                \(dollars(report.totalCost))  (\(options.runs) \(options.runs == 1 ? "run" : "runs"), \(report.scored) scored, \(report.failures) failed)"
    )
    return report.failures == 0 ? 0 : 1
  } catch {
    FileHandle.standardError.write(Data("eval: \(error)\n".utf8))
    return 2
  }
}

exit(await run())
