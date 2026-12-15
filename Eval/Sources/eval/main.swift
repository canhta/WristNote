import EngineKit
import EvalKit
import Foundation

/// Scores the OpenAI Engine against a set of fixtures and prints Commitment
/// recall, hallucinated and misattributed Items, and cost. The key is read from
/// the env file at runtime and never printed.
///
///     swift run --package-path Eval eval [--set dev|golden] [--env privates/.env]
///       [--runs 3] [--no-keywords] [--show-items] [--extraction-model <id>]
///       [--reasoning-effort none|low|medium|high|xhigh|max]
///
/// `dev` (the default) is for tuning prompts. `golden` is held out for
/// decisions: it prints scores per kind of fixture and in total only, refuses
/// `--show-items` and records the run under Eval/Results (ADR-0008).
func run() async -> Int32 {
  do {
    let options = try EvalOptions(Array(CommandLine.arguments.dropFirst()))
    let configuration = try options.configuration()
    return await EvalCommand(
      options: options, engine: "OpenAI", configuration: configuration
    ).run(
      makeEngine: {
        OpenAIEngine(
          apiKey: try Secrets.openAIKey(envFile: options.envFile),
          configuration: configuration)
      },
      print: { print($0) },
      fail: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })
  } catch {
    FileHandle.standardError.write(Data("eval: \(error)\n".utf8))
    return 2
  }
}

exit(await run())
