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
///     swift run --package-path Eval eval gate templates [--env privates/.env] [--inference openai|opencode-go]
///       [--transcription live|replay] [--judge-model <id>] [--runs 3] [--check] [--all]
///
/// the check that must pass before the app writes Notes with Templates (ADR-0012, #102): the
/// judge's held-out agreement on template adherence, each built-in Template's adherence, the fixed
/// rules under adversarial Templates, and no regression against Default. `--check` runs only the
/// offline checks; until an Engine writes with a Template (#102) only `--check` runs.
/// What the run spent on OpenAI, and what its caches saved.
func printUsage(of setup: InferenceSetup?) async {
  guard let setup else { return }
  for line in await setup.usageLines() { print(line) }
  for line in await setup.costSummary().lines() { print(line) }
}

func run() async -> Int32 {
  let arguments = Array(CommandLine.arguments.dropFirst())
  if arguments.first == "record" { return await record(Array(arguments.dropFirst())) }
  if arguments.first == "baseline" { return baseline(Array(arguments.dropFirst())) }
  if arguments.first == "compare" { return await compare(Array(arguments.dropFirst())) }
  if arguments.first == "calibrate" { return await calibrate(Array(arguments.dropFirst())) }
  if arguments.first == "gate" { return await gate(Array(arguments.dropFirst())) }
  do {
    let options = try EvalOptions.commandLine(arguments)
    let configuration = try options.configuration()
    var setup: InferenceSetup?
    let exit = await EvalCommand(
      options: options, engine: options.stages.name, configuration: configuration
    ).run(
      makeEngine: {
        let made = try InferenceSetup(options: options)
        setup = made
        return try made.engine(configuration: configuration)
      },
      makeJudge: { try (setup ?? InferenceSetup(options: options)).judge() },
      spend: { await setup?.costSummary() },
      print: { print($0) },
      fail: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })
    await printUsage(of: setup)
    return exit
  } catch {
    FileHandle.standardError.write(Data("eval: \(error)\n".utf8))
    return 2
  }
}

func compare(_ arguments: [String]) async -> Int32 {
  do {
    let options = try CompareOptions.commandLine(arguments)
    var setup: InferenceSetup?
    let exit = await CompareCommand(options: options).run(
      makeEngine: { configuration in
        let made = try setup ?? InferenceSetup(options: options.shared)
        setup = made
        return try made.engine(configuration: configuration)
      },
      makeJudge: { try (setup ?? InferenceSetup(options: options.shared)).judge() },
      spend: { await setup?.costSummary() },
      print: { print($0) },
      fail: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })
    await printUsage(of: setup)
    return exit
  } catch {
    FileHandle.standardError.write(Data("eval compare: \(error)\n".utf8))
    return 2
  }
}

func gate(_ arguments: [String]) async -> Int32 {
  do {
    let options = try GateOptions.commandLine(arguments)
    let evaluation = try options.evaluation
    var setup: InferenceSetup?
    let exit = await TemplatesGate(options: options).run(
      makeEngine: { configuration in
        let made = try setup ?? InferenceSetup(options: evaluation)
        setup = made
        return try made.engine(configuration: configuration)
      },
      makeJudge: { try (setup ?? InferenceSetup(options: evaluation)).judge() },
      print: { print($0) },
      fail: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })
    await printUsage(of: setup)
    return exit
  } catch {
    FileHandle.standardError.write(Data("eval gate: \(error)\n".utf8))
    return 2
  }
}

func record(_ arguments: [String]) async -> Int32 {
  do {
    let options = try EvalOptions.commandLine(arguments)
    let configuration = try options.configuration()
    var setup: InferenceSetup?
    let exit = await RecordCommand(
      options: options, engine: options.stages.name, configuration: configuration
    ).run(
      makeEngine: {
        let made = try InferenceSetup(options: options)
        setup = made
        return try made.engine(configuration: configuration)
      },
      makeJudge: { try (setup ?? InferenceSetup(options: options)).judge() },
      spend: { await setup?.costSummary() },
      print: { print($0) },
      fail: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })
    await printUsage(of: setup)
    return exit
  } catch {
    FileHandle.standardError.write(Data("eval record: \(error)\n".utf8))
    return 2
  }
}

func baseline(_ arguments: [String]) -> Int32 {
  do {
    let options = try EvalOptions.commandLine(arguments)
    let folder = CassetteFolder(root: options.cassettes, set: options.fixtureSet)
    let baseline = try folder.rewriteBaseline()
    print("Rewrote \(folder.baseline.path()) from \(baseline.fixtures.count) cassettes")
    return 0
  } catch {
    FileHandle.standardError.write(Data("eval baseline: \(error)\n".utf8))
    return 2
  }
}

func calibrate(_ arguments: [String]) async -> Int32 {
  do {
    let command = try CalibrateCommand(arguments)
    var setup: InferenceSetup?
    let exit = await command.run(
      makeJudge: {
        let made = try InferenceSetup(options: command.options)
        setup = made
        return try made.judge()
      },
      print: { print($0) },
      fail: { FileHandle.standardError.write(Data("\($0)\n".utf8)) })
    await printUsage(of: setup)
    return exit
  } catch {
    FileHandle.standardError.write(Data("eval calibrate: \(error)\n".utf8))
    return 2
  }
}

exit(await run())
