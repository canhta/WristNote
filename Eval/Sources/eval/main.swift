import EngineKit
import EvalKit
import Foundation

/// Scores the OpenAI Engine against a set of fixtures stage by stage
/// (ADR-0009): transcription, extraction end to end and on the reference
/// transcript, grounding, severity-weighted errors and cost. Items match by
/// the calibrated judge, `ModelConfiguration.judge`, or by the keyword rule
/// with `--no-judge`. The key is read from the env file at runtime and never
/// printed.
///
///     swift run --package-path Eval eval [--set dev|golden|templates] [--env privates/.env]
///       [--runs 3] [--no-keywords] [--no-judge] [--show-items] [--extraction-model <id>]
///       [--reasoning-effort none|low|medium|high|xhigh|max] [--template <built-in id>]
///
/// `dev` (the default) is for tuning prompts. `golden` is held out for
/// decisions: it prints scores per kind of fixture and in total only, refuses
/// `--show-items` and gold Notes not yet reviewed, and records the run under
/// Eval/Results (ADR-0008).
///
///     swift run --package-path Eval eval record [--env privates/.env] [--runs 1] [--filter ...] [--sample n]
///
/// saves the Engine's raw responses for the dev fixtures as cassettes under Eval/Cassettes and rewrites
/// their baseline; `swift test` scores them again offline. `eval baseline` rewrites the baseline
/// from the cassettes alone, after a change to the scorer.
///
///     swift run --package-path Eval eval compare <A> <B> [--set dev|golden|templates] [--runs 3] ...
///
/// runs two systems (`current`, or `extraction-model=<id>,reasoning-effort=<level>,keywords=on|off`)
/// over the same fixtures and compares the headline metrics with a paired bootstrap over fixtures.
///
///     swift run --package-path Eval eval calibrate [--split tuning|held-out] [--task item|adherence] [--env privates/.env]
///
/// runs the judge on one calibration split: tune its prompts on the tuning
/// split, which lists every pair it got wrong; the held-out split is the
/// gate's and prints aggregates only (ADR-0009).
///
///     swift run --package-path Eval eval gate templates [--env privates/.env]
///       [--transcription live|replay] [--judge-model <id>] [--runs 3] [--check] [--all]
///
/// the check that must pass before the app writes Notes with Templates (ADR-0012, #102): offline,
/// that no Template reaches extraction; the judge's held-out agreement on template adherence, each
/// built-in Template's adherence, and the fixed rules under adversarial Templates. `--check` runs
/// only the offline checks.

/// The one `InferenceSetup` of a run, made when its first Engine or judge is
/// asked for, so a command that refuses to start never reads the key and all
/// a run's calls are counted in one place.
final class RunSetup {
  private let options: EvalOptions
  private var made: InferenceSetup?

  init(options: EvalOptions) { self.options = options }

  private func setup() throws -> InferenceSetup {
    let setup = try made ?? InferenceSetup(options: options)
    made = setup
    return setup
  }

  func engine(_ configuration: ModelConfiguration) throws -> any Engine {
    try setup().engine(configuration: configuration)
  }

  func judge() throws -> any Judge { try setup().judge() }

  /// What the run spent on OpenAI, and what its caches saved; `nil` when it
  /// asked for no Engine or judge.
  func spend() async -> CostSummary? { await made?.costSummary() }
}

func say(_ line: String) { print(line) }

func complain(_ line: String) { FileHandle.standardError.write(Data("\(line)\n".utf8)) }

/// Runs one command and returns its exit code: 2, with the error under the
/// command's `name`, when its command line is refused.
func perform(_ name: String, _ command: () async throws -> Int32) async -> Int32 {
  do {
    return try await command()
  } catch {
    complain("\(name): \(error)")
    return 2
  }
}

/// Runs `command` with the setup `options` ask for, then prints what it spent.
func spending(_ options: EvalOptions, _ command: (RunSetup) async -> Int32) async -> Int32 {
  let setup = RunSetup(options: options)
  let exit = await command(setup)
  await setup.spend()?.lines().forEach(say)
  return exit
}

func run(_ arguments: [String]) async -> Int32 {
  let rest = Array(arguments.dropFirst())
  switch arguments.first {
  case "record":
    return await perform("eval record") {
      let options = try EvalOptions.commandLine(rest)
      let configuration = try options.configuration()
      return await spending(options) { setup in
        await RecordCommand(
          options: options, engine: options.stages.name, configuration: configuration
        ).run(
          makeEngine: { try setup.engine(configuration) }, makeJudge: setup.judge,
          spend: setup.spend, print: say, fail: complain)
      }
    }
  case "baseline":
    return await perform("eval baseline") {
      let options = try EvalOptions.commandLine(rest)
      let folder = CassetteFolder(root: options.cassettes, set: options.fixtureSet)
      let baseline = try folder.rewriteBaseline()
      say("Rewrote \(folder.baseline.path()) from \(baseline.fixtures.count) cassettes")
      return 0
    }
  case "compare":
    return await perform("eval compare") {
      let options = try CompareOptions.commandLine(rest)
      return await spending(options.shared) { setup in
        await CompareCommand(options: options).run(
          makeEngine: setup.engine, makeJudge: setup.judge, spend: setup.spend, print: say,
          fail: complain)
      }
    }
  case "calibrate":
    return await perform("eval calibrate") {
      let command = try CalibrateCommand(rest)
      return await command.run(
        makeJudge: RunSetup(options: command.options).judge, print: say, fail: complain)
    }
  case "gate":
    return await perform("eval gate") {
      let options = try GateOptions.commandLine(rest)
      return await spending(try options.evaluation) { setup in
        await TemplatesGate(options: options).run(
          makeEngine: setup.engine, makeJudge: setup.judge, print: say, fail: complain)
      }
    }
  default:
    return await perform("eval") {
      let options = try EvalOptions.commandLine(arguments)
      let configuration = try options.configuration()
      return await spending(options) { setup in
        await EvalCommand(
          options: options, engine: options.stages.name, configuration: configuration
        ).run(
          makeEngine: { try setup.engine(configuration) }, makeJudge: setup.judge,
          spend: setup.spend, print: say, fail: complain)
      }
    }
  }
}

exit(await run(Array(CommandLine.arguments.dropFirst())))
