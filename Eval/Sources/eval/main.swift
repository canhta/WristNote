import EngineKit
import EvalKit
import Foundation

/// Scores the OpenAI Engine against the fixtures and prints Commitment recall,
/// hallucinated Items and cost. The key is read from the env file at runtime
/// and never printed.
///
///     swift run --package-path Eval eval [--fixtures Eval/Fixtures] [--env privates/.env]
///       [--no-keywords] [--show-items]
struct Options {
  var fixtures = URL(fileURLWithPath: "Eval/Fixtures")
  var envFile = URL(fileURLWithPath: "privates/.env")
  var keywords = true
  var showItems = false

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
      "usage: eval [--fixtures <dir>] [--env <file>] [--no-keywords] [--show-items]"
    }
  }
}

func percent(_ value: Double) -> String {
  String(format: "%.1f%%", value * 100)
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
      fixtures: options.fixtures, configuration: configuration, keywords: options.keywords
    ).run(engine)

    for result in report.results {
      let elapsed = result.elapsed.formatted(
        .units(allowed: [.seconds], fractionalPart: .show(length: 1)))
      switch result.outcome {
      case .failed(let error):
        print("\(result.name)  FAILED  \(error)  (\(elapsed))")
      case .scored(let score, let draft, let usage, let cost):
        let tokens = usage.tokensByModel.map { id, tokens in
          "\(id) in \(tokens.input) (cached \(tokens.cachedInput)) out \(tokens.output)"
        }.joined(separator: ", ")
        print(
          "\(result.name)  mode \(draft.mode.rawValue)  Commitments \(score.recalledCommitments)/\(score.goldCommitments)  hallucinated \(score.hallucinatedItems)/\(score.predictedItems)  audio \(String(format: "%.1f", usage.audioSeconds)) s  \(tokens)  cost \(dollars(cost))  (\(elapsed))"
        )
        if options.showItems {
          for segment in draft.segments { print("    transcript [\(segment.id)] \(segment.text)") }
          for item in draft.items {
            print(
              "    \(item.kind.rawValue) [\(item.owner) \(item.confidence) due \(String(describing: item.due)) at \(item.evidence.timestampMilliseconds) ms]: \(item.text)"
            )
          }
        }
      }
    }

    print("")
    for group in report.groups {
      let score = report.total(group: group)
      print(
        "\(group): Commitment recall \(percent(score.commitmentRecall)) (\(score.recalledCommitments)/\(score.goldCommitments)), hallucinated \(percent(score.hallucinationRate)) (\(score.hallucinatedItems)/\(score.predictedItems))"
      )
    }
    let total = report.total
    print("")
    print(
      "Commitment recall   \(percent(total.commitmentRecall))  (\(total.recalledCommitments)/\(total.goldCommitments), target >= 90%)"
    )
    print(
      "Hallucinated Items  \(percent(total.hallucinationRate))  (\(total.hallucinatedItems)/\(total.predictedItems), target <= 3%)"
    )
    print(
      "Cost                \(dollars(report.totalCost))  (\(report.scores.count) scored, \(report.failures) failed)"
    )
    return report.failures == 0 ? 0 : 1
  } catch {
    FileHandle.standardError.write(Data("eval: \(error)\n".utf8))
    return 2
  }
}

exit(await run())
