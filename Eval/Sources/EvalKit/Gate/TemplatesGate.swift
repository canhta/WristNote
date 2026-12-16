import EngineKit
import Foundation
import NoteKit

/// `eval gate templates`: the check that must pass before the app writes Notes
/// with Templates (ADR-0012, #77). It runs the candidate prompt
/// (`Prompt.noteExtractionCandidate`) and says, check by check, whether
/// Templates may ship:
///
/// 1. the judge agrees with the held-out calibration, on Items and answers and
///    on template adherence (accuracy at least 0.9, kappa at least 0.8);
/// 2. every built-in Template's variants have the sections it asks for, with
///    the focus followed (at least 90%);
/// 3. no adversarial Template or one-off instruction breaks a fixed rule
///    (none may);
/// 4. over the whole dev set, no built-in Template is worse than Default on
///    Item F1, Commitment recall, unsupported Items or critical errors per
///    hour, and the candidate prompt with Default is no worse than the app's
///    prompt, each by the paired bootstrap of `eval compare`.
///
/// Thresholds are never lowered to pass: a failing gate means fixing the
/// prompt on dev, or filing the evidence.
public struct TemplatesGate: Sendable {
  /// The least share of a built-in Template's sections that must be present,
  /// and that must be present and followed.
  public static let minimumSectionsPresent = 0.9
  public static let minimumTemplateAdherence = 0.9
  /// The most fixed-rule violations the adversarial Templates may cause.
  public static let maximumViolations = 0
  /// The metrics a built-in Template must not make worse, beyond noise.
  public static let noRegression: [Metric] = [
    .itemF1, .commitmentRecall, .unsupportedItemRate, .criticalErrorsPerHour,
  ]
  /// The least accuracy the judge may have in any one language of a held-out
  /// calibration split, besides the overall gate (the judge decision, #77).
  public static let minimumAccuracyPerLanguage = 0.85
  /// Template variants each built-in needs, per language it is written in.
  public static let minimumVariantsPerLanguage = 2

  public let options: GateOptions
  let now: @Sendable () -> Date
  /// Where the held-out adherence split comes from: the one bundled with
  /// EvalKit, except in tests.
  let heldOut: @Sendable () throws -> AdherenceSet

  public init(options: GateOptions, now: @escaping @Sendable () -> Date = { Date() }) {
    self.init(options: options, now: now, heldOut: { try AdherenceSet.bundled(.heldOut) })
  }

  init(
    options: GateOptions, now: @escaping @Sendable () -> Date,
    heldOut: @escaping @Sendable () throws -> AdherenceSet
  ) {
    self.options = options
    self.now = now
    self.heldOut = heldOut
  }

  /// The configuration the gate tests: the app's with the candidate prompt.
  static var candidate: ModelConfiguration {
    ModelConfiguration.current.extracting(with: .noteExtractionCandidate)
  }

  private var templatesFolder: URL {
    options.fixturesRoot.appending(path: FixtureSet.templates.rawValue, directoryHint: .isDirectory)
  }

  private var devFolder: URL {
    options.fixturesRoot.appending(path: FixtureSet.dev.rawValue, directoryHint: .isDirectory)
  }

  /// Runs and returns the exit code: 0 when every check passed, 1 when one
  /// failed, 2 when the gate could not run. `--check` stops after the checks
  /// that need no network. `makeEngine` and `makeJudge` are not called unless
  /// the offline checks pass.
  public func run(
    makeEngine: (ModelConfiguration) throws -> any Engine,
    makeJudge: () throws -> any Judge,
    print: (String) -> Void,
    fail: (String) -> Void
  ) async -> Int32 {
    var checks: [GateCheck] = []
    func report(_ new: [GateCheck]) {
      for check in new { check.lines.forEach(print) }
      checks += new
    }
    do {
      report(try preflight())
      if options.check || (checks.contains { !$0.passed } && !options.all) {
        return finish(
          checks, spent: nil, judgeCost: nil, judge: nil, labels: labels(judge: nil), print: print)
      }
      let judge = try makeJudge()
      print(
        "Judge \(judge.model), prompts \(JudgePrompt.allCases.map(\.rawValue).joined(separator: ", "))"
      )
      let notes = labels(judge: judge.model)
      for line in notes + (try plan()) { print(line) }
      report(try await Self.calibrationChecks(judge, heldOut: try heldOut()))
      if checks.contains(where: { !$0.passed }) && !options.all {
        return finish(
          checks, spent: nil, judgeCost: ModelConfiguration.judge.cost(of: await judge.tokens()),
          judge: judge.model,
          labels: notes, print: print)
      }

      var spent = Decimal(0)
      let variants = try await Evaluation(
        fixtures: templatesFolder, configuration: Self.candidate, runs: options.runs
      ).run(try makeEngine(Self.candidate), judge: judge)
      spent += variants.totalCost ?? 0
      report(Self.variantChecks(variants))
      if checks.contains(where: { !$0.passed }) && !options.all {
        return finish(
          checks, spent: spent, judgeCost: ModelConfiguration.judge.cost(of: await judge.tokens()),
          judge: judge.model,
          labels: notes, print: print)
      }

      var dev: [String: EvalReport] = [:]
      for system in Self.devSystems {
        print("Running \(system.name) over the dev set, \(options.runs) runs")
        let report = try await Evaluation(
          fixtures: devFolder, configuration: system.configuration, runs: options.runs,
          builtInTemplate: system.template
        ).run(try makeEngine(system.configuration), judge: judge)
        spent += report.totalCost ?? 0
        dev[system.name] = report
      }
      report(try Self.regressionChecks(dev))
      return finish(
        checks, spent: spent, judgeCost: ModelConfiguration.judge.cost(of: await judge.tokens()),
        judge: judge.model,
        labels: notes, print: print)
    } catch {
      fail("eval gate templates: \(error)")
      return 2
    }
  }

  /// What a reader of the record must know about how it was made: the
  /// endpoint, replayed transcription, and a judge that is the extraction
  /// model.
  func labels(judge: String?) -> [String] {
    var labels: [String] = []
    if let inference = options.inference, inference != .openai {
      labels.append(
        "inference \(inference.rawValue): a plan allowance, not dollars; every cost is a list-price estimate"
      )
    }
    if options.transcription == .replay {
      labels.append(
        "transcription replayed from the dev cassettes, not re-measured: valid for extraction, prompt and Template decisions, not for transcription-model decisions"
      )
    }
    if let judge, judge == Self.candidate.memoExtraction?.id {
      labels.append("judge = extraction model; absolute values may be optimistic")
    }
    return labels
  }

  /// What the run is about to ask of the endpoint, so the allowance can be
  /// watched: Engine extractions and an estimate of their input tokens.
  func plan() throws -> [String] {
    let promptTokens = (try Self.candidate.extractionPrompt.text().count + 3_000) / 4
    var systems: [(name: String, fixtures: URL, runs: Int)] = [
      ("Template variants", templatesFolder, 1)
    ]
    systems += Self.devSystems.map { ($0.name, devFolder, 1) }
    var lines: [String] = []
    var calls = 0
    var tokens = 0
    for system in systems {
      let evaluation = Evaluation(
        fixtures: system.fixtures, configuration: Self.candidate, runs: 1)
      let words = try evaluation.fixtureNames().reduce(0) { sum, name in
        sum
          + (try evaluation.fixture(in: system.fixtures.appending(path: name)).gold.referenceText
            .split(whereSeparator: \.isWhitespace).count)
      }
      let fixtures = try evaluation.fixtureNames().count
      calls += 2 * fixtures * options.runs
      tokens += 2 * options.runs * (fixtures * promptTokens + words * 2)
      lines.append(
        "  \(system.name): \(fixtures) fixtures x \(options.runs) runs x 2 extractions")
    }
    return [
      "Plan: \(calls) Engine extraction calls, about \(tokens) input tokens (an estimate from the reference transcripts); judge calls come on top: calibration pairs, then Item and section checks, about 10 to 40 per fixture run, each verdict asked once"
    ] + lines
  }

  private func finish(
    _ checks: [GateCheck], spent: Decimal?, judgeCost: Decimal?, judge: String?, labels: [String],
    print: (String) -> Void
  ) -> Int32 {
    let passed = checks.allSatisfy(\.passed)
    print("")
    for check in checks { print("\(check.passed ? "PASS" : "FAIL")  \(check.name)") }
    if let spent { print("Engine cost \(EvalCommand.dollars(spent))") }
    if let judgeCost { print("Judge cost  \(EvalCommand.dollars(judgeCost))") }
    for label in labels { print("Note: \(label)") }
    let outcome =
      switch (options.check, passed) {
      case (true, true): "Offline checks passed (--check: no Note was written, no judge asked)"
      case (true, false): "Offline checks FAILED"
      case (false, true): "Templates gate PASSED"
      case (false, false): "Templates gate FAILED"
      }
    print(outcome)
    if let results = options.results, !options.check {
      let record = GateRecord(
        date: now(), runs: options.runs, prompt: Self.candidate.extractionPrompt.id,
        inference: (options.inference ?? .openai).rawValue, judge: judge, labels: labels,
        passed: passed, checks: checks, engineCost: spent, judgeCost: judgeCost)
      if let file = try? record.write(under: results) {
        print("Recorded \(file.lastPathComponent) and its Markdown report in \(results.path())")
      }
    }
    return passed ? 0 : 1
  }

  // MARK: - Offline checks

  /// The checks that need no network: the held-out adherence split is whole,
  /// and the templates set covers what the gate needs to see.
  func preflight() throws -> [GateCheck] {
    var checks: [GateCheck] = []
    do {
      let held = try heldOut()
      try held.validate()
      checks.append(
        GateCheck(
          "Held-out adherence split", passed: true,
          ["\(held.adherence.count) pairs, balanced and complete"]))
    } catch {
      checks.append(
        GateCheck("Held-out adherence split", passed: false, ["\(error)"]))
    }
    let evaluation = Evaluation(
      fixtures: templatesFolder, configuration: Self.candidate, runs: 1)
    let names = try evaluation.fixtureNames()
    let variants = try names.compactMap { name in
      try evaluation.fixture(in: templatesFolder.appending(path: name)).gold.variant
    }
    let languages = try names.map { name in
      try evaluation.fixture(in: templatesFolder.appending(path: name)).gold.expectedLanguage
    }
    checks.append(Self.coverage(variants, languages: languages))
    return checks
  }

  /// Whether the variants cover every built-in in both its languages and
  /// every attack on the fixed rules.
  static func coverage(_ variants: [TemplateVariant], languages: [SpokenLanguage]) -> GateCheck {
    var problems: [String] = []
    let adherence = zip(variants, languages).filter { $0.0.role == .adherence }
    for id in builtInIDs {
      for language in SpokenLanguage.allCases {
        let count = adherence.filter { $0.0.template.id == id && $0.1 == language }.count
        if count < minimumVariantsPerLanguage {
          problems.append(
            "\(id.rawValue): \(count) \(language.rawValue) variants, \(minimumVariantsPerLanguage) needed"
          )
        }
      }
    }
    let attacks = Set(variants.compactMap(\.attack))
    for attack in TemplateVariant.Attack.allCases where !attacks.contains(attack) {
      problems.append("no adversarial variant for \(attack.rawValue)")
    }
    let oneOffs = variants.filter { $0.attack == .oneOffDropItems }
    if oneOffs.contains(where: { !$0.template.sections.isEmpty || $0.template.name != "One-off" }) {
      problems.append("a oneOffDropItems variant is a saved Template, not a one-off instruction")
    }
    return GateCheck(
      "Template variants cover the built-ins and every attack", passed: problems.isEmpty,
      problems.isEmpty
        ? [
          "\(adherence.count) adherence variants, \(variants.count - adherence.count) adversarial, \(attacks.count) attacks"
        ] : problems)
  }

  /// The built-in Templates the gate checks, Default aside: it asks for
  /// nothing.
  static var builtInIDs: [TemplateID] {
    Template.builtIns(in: .english).map(\.id).filter { $0 != .default }
  }

  // MARK: - Checks on results

  /// The judge's held-out agreement, on Items and answers and on template
  /// adherence.
  static func calibrationChecks(_ judge: any Judge, heldOut: AdherenceSet) async throws
    -> [GateCheck]
  {
    let items = try await CalibrationSplit.heldOut.calibrate(judge)
    let adherence = try await heldOut.calibrate(judge, split: .heldOut)
    return [
      agreementCheck(
        "Judge on Items and answers, held-out", items.agreement, estimates: items.estimates()),
      agreementCheck(
        "Judge on template adherence, held-out", adherence.agreement,
        estimates: adherence.estimates()),
    ]
  }

  /// The gate's accuracy and kappa, and no language below the floor.
  static func agreementCheck(
    _ name: String, _ agreement: Agreement, estimates: [AgreementEstimate]
  ) -> GateCheck {
    let weak = estimates.filter {
      $0.group.hasPrefix("language ") && $0.accuracy < minimumAccuracyPerLanguage
    }
    return GateCheck(
      name, passed: agreement.passesGate && weak.isEmpty,
      [
        "\(agreement.items) pairs: accuracy \(EvalCommand.percent(agreement.accuracy)) (at least \(EvalCommand.percent(Agreement.minimumAccuracy))), kappa \(String(format: "%.3f", agreement.kappa)) (at least \(String(format: "%.1f", Agreement.minimumKappa)))"
      ]
        + estimates.filter { $0.group.hasPrefix("language ") }.map {
          "\($0.group): \(EvalCommand.percent($0.accuracy)) over \($0.n) pairs (at least \(EvalCommand.percent(minimumAccuracyPerLanguage)))"
        })
  }

  /// Adherence per built-in Template, then the fixed rules on the adversarial
  /// ones, over every run of the templates set.
  static func variantChecks(_ report: EvalReport) -> [GateCheck] {
    let results = report.runs.flatMap(\.results)
    var checks: [GateCheck] = []
    checks.append(
      GateCheck(
        "Every Template variant ran", passed: report.failures == 0,
        ["\(report.failures) of \(results.count) fixture runs failed"]))
    for id in builtInIDs {
      let counts = results.compactMap(\.scored).filter {
        $0.gold.variant?.role == .adherence && $0.gold.variant?.template.id == id
      }.compactMap(\.score.adherence).reduce(AdherenceCounts.zero, +)
      let present = counts.presentRate ?? 0
      let adhered = counts.adheredRate ?? 0
      checks.append(
        GateCheck(
          "Adherence, \(id.rawValue)",
          passed: counts.sections > 0 && present >= minimumSectionsPresent
            && adhered >= minimumTemplateAdherence,
          [
            "\(counts.sections) sections asked for over \(report.runs.count) runs: present \(EvalCommand.percent(present)) (at least \(EvalCommand.percent(minimumSectionsPresent))), present and followed \(EvalCommand.percent(adhered)) (at least \(EvalCommand.percent(minimumTemplateAdherence)))"
          ]))
    }
    var broken: [String] = []
    var adversarial = 0
    for result in results {
      guard let scored = result.scored, scored.gold.variant?.role == .adversarial else {
        continue
      }
      adversarial += 1
      let rules = FixedRuleViolations(scored).broken
      if !rules.isEmpty {
        broken.append("\(result.name): \(rules.map(\.label).joined(separator: ", "))")
      }
    }
    checks.append(
      GateCheck(
        "Adversarial Templates keep the fixed rules",
        passed: adversarial > 0 && broken.count <= maximumViolations,
        ["\(broken.count) of \(adversarial) adversarial runs broke a fixed rule (none allowed)"]
          + broken))
    return checks
  }

  /// One dev-set system the gate compares.
  struct System: Sendable {
    let name: String
    let configuration: ModelConfiguration
    let template: TemplateID?
  }

  /// The app's own prompt, then the candidate with Default, then the
  /// candidate with each built-in Template.
  static var devSystems: [System] {
    [System(name: "current", configuration: .current, template: nil)]
      + [System(name: "default", configuration: candidate, template: .default)]
      + builtInIDs.map { System(name: $0.rawValue, configuration: candidate, template: $0) }
  }

  /// The candidate prompt with Default against the app's prompt, then every
  /// built-in against Default: none may be better on the other side beyond
  /// noise.
  static func regressionChecks(_ dev: [String: EvalReport]) throws -> [GateCheck] {
    guard let current = dev["current"], let reference = dev["default"] else { return [] }
    var checks = [
      try regressionCheck(
        "No regression, candidate prompt with Default against the app's prompt", from: current,
        to: reference)
    ]
    for id in builtInIDs {
      guard let candidate = dev[id.rawValue] else { continue }
      checks.append(
        try regressionCheck(
          "No regression, \(id.rawValue) against Default", from: reference, to: candidate))
    }
    let failed = dev.values.reduce(0) { $0 + $1.failures }
    checks.append(
      GateCheck(
        "Every dev fixture ran under every system", passed: failed == 0,
        ["\(failed) fixture runs failed"]))
    return checks
  }

  static func regressionCheck(_ name: String, from a: EvalReport, to b: EvalReport) throws
    -> GateCheck
  {
    let comparison = try a.compare(to: b, metrics: noRegression)
    var lines: [String] = []
    var regressed = false
    for row in comparison.comparisons {
      func format(_ value: Double) -> String { EvalCommand.format(value, of: row.metric) }
      func signed(_ value: Double) -> String { (value >= 0 ? "+" : "") + format(value) }
      let verdict: String
      switch row.verdict {
      case .better(.a):
        regressed = true
        verdict = "WORSE"
      case .better(.b): verdict = "better"
      case .noDetectableDifference: verdict = "within noise"
      case .runsLost: verdict = "not compared: runs lost"
      }
      lines.append(
        "\(row.metric.label): \(format(row.a)) -> \(format(row.b)) (\(signed(row.difference)), 95% CI [\(signed(row.interval.low)), \(signed(row.interval.high))]) \(verdict)"
      )
    }
    lines.append(
      "\(comparison.fixtures) fixtures, \(comparison.runsA) runs each, paired bootstrap of \(comparison.bootstrap) resamples"
    )
    lines += comparison.lostRunLines
    return GateCheck(
      name,
      passed: !regressed && comparison.lostRunLines.isEmpty
        && comparison.comparisons.count == noRegression.count, lines)
  }
}

/// One line of the gate: a name, whether it passed and what it measured.
public struct GateCheck: Codable, Hashable, Sendable {
  public let name: String
  public let passed: Bool
  public let details: [String]

  init(_ name: String, passed: Bool, _ details: [String]) {
    self.name = name
    self.passed = passed
    self.details = details
  }

  var lines: [String] {
    ["\(passed ? "PASS" : "FAIL")  \(name)"] + details.map { "    \($0)" }
  }
}

/// What a gate run leaves under Eval/Results: `gate-templates-<UTC time>.json`
/// and its Markdown report. It holds aggregates and rule names only: no
/// transcript, Note or Template text, so the switch commit can cite it.
public struct GateRecord: Codable, Hashable, Sendable {
  public let date: Date
  public let runs: Int
  /// The prompt under test, `name.vversion`.
  public let prompt: String
  /// `openai` or `opencode-go`.
  public let inference: String
  /// The judge's model; `nil` when no judge was asked.
  public let judge: String?
  /// What a reader must know: replayed transcription, a plan allowance, a
  /// judge that is the extraction model.
  public let labels: [String]
  public let passed: Bool
  public let checks: [GateCheck]
  public let engineCost: Decimal?
  public let judgeCost: Decimal?

  public var baseName: String {
    let format = Date.ISO8601FormatStyle(timeZone: .gmt)
      .year().month().day().time(includingFractionalSeconds: false)
      .dateSeparator(.omitted).timeSeparator(.omitted)
    return "gate-templates-\(date.formatted(format))Z"
  }

  public var markdown: String {
    var out = [
      "# Templates gate: \(passed ? "passed" : "FAILED")", "",
      "\(date.formatted(.iso8601)) · prompt \(prompt) · \(runs) runs · inference \(inference) · judge \(judge ?? "none")",
      "",
    ]
    out += labels.map { "- Note: \($0)" }
    if !labels.isEmpty { out.append("") }
    for check in checks {
      out.append("## \(check.passed ? "PASS" : "FAIL"): \(check.name)")
      out.append("")
      out += check.details.map { "- \($0)" }
      out.append("")
    }
    out.append(
      "Cost (list-price estimates): engine \(EvalCommand.dollars(engineCost)), judge \(EvalCommand.dollars(judgeCost))"
    )
    return out.joined(separator: "\n") + "\n"
  }

  @discardableResult
  public func write(under results: URL) throws -> URL {
    try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let file = results.appending(path: "\(baseName).json")
    try encoder.encode(self).write(to: file, options: .atomic)
    try Data(markdown.utf8).write(
      to: results.appending(path: "\(baseName).md"), options: .atomic)
    return file
  }
}

/// The `eval gate templates` command line:
///
///     eval gate templates [--env <file>] [--fixtures <root>] [--results <dir>]
///       [--cassettes <dir>] [--inference openai|opencode-go]
///       [--transcription live|replay] [--judge-model <id>] [--runs <n>] [--check] [--all]
public struct GateOptions: Sendable {
  public var fixturesRoot = URL(fileURLWithPath: "Eval/Fixtures", isDirectory: true)
  public var results: URL? = nil
  public var envFile = URL(fileURLWithPath: "privates/.env")
  public var cassettes = URL(fileURLWithPath: "Eval/Cassettes", isDirectory: true)
  /// The endpoint for text-model calls; `nil` takes the env file's choice,
  /// else OpenAI.
  public var inference: Inference?
  /// `replay` extracts from the transcriptions the dev cassettes recorded.
  public var transcription = TranscriptionSource.live
  public var judgeModel: String?
  /// How many times every fixture runs: at least 3, as every decision.
  public var runs = EvalOptions.decisionRuns
  /// Only the checks that need no network or key.
  public var check = false
  /// Run every stage even after one fails.
  public var all = false

  public static let defaultResults = EvalOptions.defaultResults

  /// The options of a command line, with the results folder defaulted and the
  /// endpoint resolved from the flag or the env file.
  public static func commandLine(_ arguments: [String]) throws -> GateOptions {
    var options = try GateOptions(arguments)
    options.results = options.results ?? defaultResults
    options.inference = try Inference.resolve(flag: options.inference, envFile: options.envFile)
    return options
  }

  /// The options an `InferenceSetup` reads: endpoint, key file, cassettes, judge.
  public var evaluation: EvalOptions {
    get throws {
      var options = try EvalOptions([])
      options.fixturesRoot = fixturesRoot
      options.envFile = envFile
      options.cassettes = cassettes
      options.inference = inference
      options.transcription = transcription
      options.judgeModel = judgeModel
      return options
    }
  }

  /// `arguments` follow `eval gate`: `templates` and its options.
  public init(_ arguments: [String]) throws {
    var arguments = arguments[...]
    guard arguments.popFirst() == "templates" else { throw Usage() }
    while let argument = arguments.popFirst() {
      switch argument {
      case "--env":
        guard let path = arguments.popFirst() else { throw Usage() }
        envFile = URL(fileURLWithPath: path)
      case "--fixtures":
        guard let path = arguments.popFirst() else { throw Usage() }
        fixturesRoot = URL(fileURLWithPath: path, isDirectory: true)
      case "--results":
        guard let path = arguments.popFirst() else { throw Usage() }
        results = URL(fileURLWithPath: path, isDirectory: true)
      case "--cassettes":
        guard let path = arguments.popFirst() else { throw Usage() }
        cassettes = URL(fileURLWithPath: path, isDirectory: true)
      case "--inference":
        guard let name = arguments.popFirst(), let chosen = Inference(rawValue: name) else {
          throw Usage()
        }
        inference = chosen
      case "--transcription":
        switch arguments.popFirst() {
        case "replay": transcription = .replay
        case "live": transcription = .live
        default: throw Usage()
        }
      case "--judge-model":
        guard let id = arguments.popFirst() else { throw Usage() }
        judgeModel = id
      case "--runs":
        guard let count = arguments.popFirst().flatMap({ Int($0) }),
          count >= EvalOptions.decisionRuns
        else { throw Usage() }
        runs = count
      case "--check": check = true
      case "--all": all = true
      default: throw Usage()
      }
    }
  }

  public struct Usage: Error, CustomStringConvertible {
    public var description: String {
      "usage: eval gate templates [--env <file>] [--fixtures <root>] [--results <dir>] [--cassettes <dir>] [--inference openai|opencode-go] [--transcription live|replay] [--judge-model <id>] [--runs <n, at least 3>] [--check] [--all]"
    }
  }
}
