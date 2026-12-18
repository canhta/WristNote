import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

@Suite struct SystemSpecTests {
  @Test func currentChangesNothing() throws {
    let spec = try SystemSpec("current")
    #expect(spec.extractionModel == nil && spec.reasoningEffort == nil && spec.keywords == nil)
  }

  @Test func keyValuePairsChooseTheModelEffortAndKeywords() throws {
    let spec = try SystemSpec("extraction-model=gpt-6-luna,reasoning-effort=low,keywords=off")
    #expect(spec.extractionModel == "gpt-6-luna")
    #expect(spec.reasoningEffort == .low)
    #expect(spec.keywords == false)
  }

  @Test func anythingElseIsRefused() {
    for text in ["", "gpt-6-luna", "model=x", "reasoning-effort=extreme", "keywords=maybe", "a=b="]
    {
      #expect(throws: SystemSpec.Invalid.self, "\(text)") { try SystemSpec(text) }
    }
  }

  @Test func theTemplatePromptCandidateIsChosenByVersionAndTheAppsStaysTheDefault() throws {
    let spec = try SystemSpec("extraction-prompt=4")
    #expect(spec.extractionPrompt == .noteExtractionCandidate)
    let options = spec.apply(to: try EvalOptions([], comparing: true))
    #expect(try options.configuration().extractionPrompt == .noteExtractionCandidate)
    #expect(
      try EvalOptions([], comparing: true).configuration().extractionPrompt == .noteExtraction)
    let direct = try EvalOptions(["--extraction-prompt", "4", "--extraction-model", "gpt-5.4-mini"])
    #expect(try direct.configuration().extractionPrompt == .noteExtractionCandidate)
    #expect(try direct.configuration().memoExtraction?.id == "gpt-5.4-mini")
    #expect(
      RunDescription(
        engine: "OpenAI", configuration: try direct.configuration(), keywords: true, runs: 1
      ).prompts.first == "note-extraction.v4")
    for text in ["extraction-prompt=2", "extraction-prompt=v4", "extraction-prompt="] {
      #expect(throws: SystemSpec.Invalid.self, "\(text)") { try SystemSpec(text) }
    }
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--extraction-prompt", "5"]) }
  }

  @Test func theLanguageHintIsOnForTheAppAndOffDropsEveryLanguage() throws {
    let current = try EvalOptions([], comparing: true)
    #expect(try current.configuration().transcriptionLanguages == ["en", "vi"])
    let off = try SystemSpec("language-hint=off").apply(to: current)
    #expect(try off.configuration().transcriptionLanguages.isEmpty)
    #expect(
      RunDescription(
        engine: "OpenAI", configuration: try off.configuration(), keywords: true, runs: 1
      ).languages.isEmpty)
    let on = try SystemSpec("language-hint=on").apply(to: current)
    #expect(try on.configuration().transcriptionLanguages == ["en", "vi"])
    let both = try SystemSpec("language-hint=off,extraction-model=gpt-5.4-mini").apply(to: current)
    #expect(try both.configuration().transcriptionLanguages.isEmpty)
    #expect(try both.configuration().memoExtraction?.id == "gpt-5.4-mini")
    for text in ["language-hint=vi", "language-hint="] {
      #expect(throws: SystemSpec.Invalid.self, "\(text)") { try SystemSpec(text) }
    }
  }

  @Test func aSystemChangesOnlyWhatItNames() throws {
    let base = try EvalOptions(["--no-keywords", "--reasoning-effort", "high"], comparing: true)
    let options = try SystemSpec("extraction-model=gpt-6-luna").apply(to: base)
    #expect(options.extractionModel == "gpt-6-luna")
    #expect(options.reasoningEffort == .high)
    #expect(!options.keywords)
  }
}

@Suite struct CompareOptionsTests {
  @Test func twoSystemsAndTheSharedOptions() throws {
    let options = try CompareOptions([
      "current", "extraction-model=gpt-6-luna", "--runs", "2", "--set", "dev",
    ])
    #expect(options.a.text == "current")
    #expect(options.b.extractionModel == "gpt-6-luna")
    #expect(options.shared.runs == 2)
    #expect(options.options(of: .b).extractionModel == "gpt-6-luna")
    #expect(options.options(of: .a).extractionModel == nil)
  }

  @Test func aComparisonIsADecisionSoItRunsThreeTimesUnlessToldOtherwise() throws {
    #expect(try CompareOptions(["current", "keywords=off"]).shared.runs == 3)
    #expect(try CompareOptions(["current", "keywords=off", "--runs", "1"]).shared.runs == 1)
  }

  @Test func aDevRunIsOneRunAndAGoldenRunIsADecision() throws {
    #expect(try EvalOptions([]).runs == 1)
    #expect(try EvalOptions(["--set", "golden"]).runs == 3)
    #expect(try EvalOptions(["--set", "golden", "--runs", "1"]).runs == 1)
    #expect(try EvalOptions(["--runs", "5"]).runs == 5)
  }

  @Test func aGoldenComparisonOnTheReferenceTranscriptMayRunOnGo() throws {
    let go = try CompareOptions.commandLine([
      "extraction-model=gpt-6-luna", "extraction-model=gpt-5.6-luna", "--set", "golden",
      "--transcription", "reference", "--inference", "opencode-go",
    ])
    #expect(go.shared.transcription == .reference)
    #expect(go.shared.inference == .opencodeGo)
    #expect(throws: EvalOptions.InferenceOnGolden.self) {
      try CompareOptions.commandLine([
        "current", "keywords=off", "--set", "golden", "--transcription", "replay",
      ])
    }
  }

  @Test func missingSystemsAreAUsageError() {
    #expect(throws: CompareOptions.Usage.self) { try CompareOptions([]) }
    #expect(throws: CompareOptions.Usage.self) { try CompareOptions(["current"]) }
    #expect(throws: CompareOptions.Usage.self) { try CompareOptions(["--runs", "2", "current"]) }
  }
}

@Suite struct CompareCommandTests {
  private let instant = Date(timeIntervalSince1970: 1_797_213_600)

  struct Transcript {
    var lines: [String] = []
    var errors: [String] = []
    var exit: Int32 = 0
    var text: String { lines.joined(separator: "\n") }
  }

  private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "eval-results-\(UUID().uuidString)")
  }

  private static let names = (0..<8).map { "memo-\($0)" }

  private func golds() -> [String: GoldNote] {
    Dictionary(
      uniqueKeysWithValues: Self.names.map {
        ($0, EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"]))
      })
  }

  /// An engine that finds the Commitment in every fixture, or in none.
  private func engine(findingIt: Bool) -> ScriptedEngine {
    let right = EvalFixture.draft(commitment: "Send Lan the deck.")
    let wrong = NoteDraft(title: "t", oneLiner: "o", mode: .memo, items: [], segments: [])
    return ScriptedEngine(
      drafts: Dictionary(uniqueKeysWithValues: Self.names.map { ($0, findingIt ? right : wrong) }))
  }

  private func compare(
    _ arguments: [String], root: URL, results: URL? = nil, judge: KnownJudge = KnownJudge(),
    engines: @escaping @Sendable (ModelConfiguration) -> any Engine
  ) async throws -> (Transcript, [ModelConfiguration]) {
    let options = try CompareOptions(
      arguments + ["--fixtures", root.path(), "--results", (results ?? scratch()).path()])
    var transcript = Transcript()
    var configurations: [ModelConfiguration] = []
    transcript.exit = await CompareCommand(options: options, engine: "Scripted", now: { instant })
      .run(
        makeEngine: {
          configurations.append($0)
          return engines($0)
        },
        makeJudge: { judge },
        print: { transcript.lines.append($0) },
        fail: { transcript.errors.append($0) })
    return (transcript, configurations)
  }

  @Test func aSystemThatFindsTheCommitmentsBeatsOneThatDoesNotAndTheTableSaysSo() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, configurations) = try await compare(
      ["current", "extraction-model=gpt-5.4-mini", "--runs", "2"], root: root
    ) { configuration in
      engine(findingIt: configuration.memoExtraction?.id == "gpt-5.4-mini")
    }

    #expect(run.exit == 0, "\(run.errors)")
    #expect(
      configurations.map { $0.memoExtraction?.id } == [
        ModelConfiguration.current.memoExtraction?.id, "gpt-5.4-mini",
      ])
    #expect(run.text.contains("8 fixtures, 8 paired"))
    #expect(run.text.contains("2 runs each"))
    let recall = try #require(run.lines.first { $0.hasPrefix("Commitment recall") })
    #expect(recall.contains("0.0%") && recall.contains("100.0%") && recall.contains("+100.0%"))
    #expect(recall.hasSuffix("B better"))
    let critical = try #require(run.lines.first { $0.hasPrefix("Critical errors/h") })
    #expect(critical.hasSuffix("B better"))
    #expect(run.text.contains("Min detectable"))
    #expect(run.text.contains("only when the interval of B - A excludes zero"))
  }

  @Test func aComparisonAcrossExtractionModelsRefusesAJudgeThatIsOneOfThem() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, configurations) = try await compare(
      ["current", "extraction-model=gpt-5.4-mini"], root: root,
      judge: KnownJudge(model: "gpt-6-luna")
    ) { _ in engine(findingIt: true) }

    #expect(run.exit == 2)
    #expect(configurations.isEmpty)
    let message = run.errors.joined()
    #expect(message.contains("none of the compared models"))
    #expect(message.contains("gpt-6-luna"))
  }

  @Test func aComparisonOnOneExtractionModelMayBeJudgedByIt() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, _) = try await compare(
      ["current", "keywords=off", "--runs", "1"], root: root, judge: KnownJudge(model: "gpt-6-luna")
    ) { _ in engine(findingIt: true) }

    #expect(run.exit == 0, "\(run.errors)")
  }

  @Test func aComparisonAcrossModelsMayBeJudgedByAThirdModel() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, _) = try await compare(
      ["current", "extraction-model=gpt-5.4-mini", "--runs", "1"], root: root,
      judge: KnownJudge(model: "gpt-6.2-sol")
    ) { _ in engine(findingIt: true) }

    #expect(run.exit == 0, "\(run.errors)")
  }

  @Test func aDevComparisonWritesItsRecordAndReportUnderResultsDev() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let results = scratch()
    let (run, _) = try await compare(
      ["current", "extraction-model=gpt-5.4-mini", "--runs", "1"], root: root, results: results
    ) { configuration in
      engine(findingIt: configuration.memoExtraction?.id == "gpt-5.4-mini")
    }

    #expect(run.exit == 0, "\(run.errors)")
    let folder = results.appending(path: "dev")
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path()).sorted()
    #expect(files == ["dev-compare-20261214T020000Z.json", "dev-compare-20261214T020000Z.md"])
    let report = try String(contentsOf: folder.appending(path: files[1]), encoding: .utf8)
    for part in [
      "# Eval comparison: dev", "- A: `current`", "- B: `extraction-model=gpt-5.4-mini`",
      "- A: `current` (extraction gpt-6-luna, reasoning effort none,",
      "- B: `extraction-model=gpt-5.4-mini` (extraction gpt-5.4-mini, reasoning effort none,",
      "| Commitment recall | 0.0% | 100.0% | +100.0% |", "**B better**", "## System B on its own",
      "## Judge calibration",
    ] {
      #expect(report.contains(part), "missing \(part)")
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      ComparisonRecord.self, from: Data(contentsOf: folder.appending(path: files[0])))
    #expect(record.systems == ["current", "extraction-model=gpt-5.4-mini"])
    #expect(record.a.detail != nil)
  }

  @Test func twoIdenticalSystemsAreNotSeparated() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, _) = try await compare(
      ["current", "reasoning-effort=high", "--runs", "1"], root: root
    ) {
      _ in engine(findingIt: true)
    }

    let recall = try #require(run.lines.first { $0.hasPrefix("Commitment recall") })
    #expect(recall.hasSuffix("no detectable difference"))
    #expect(!run.text.contains("A better") && !run.text.contains("B better"))
  }

  @Test func aSystemThatNamesAModelThatIsNotACandidateStopsTheComparison() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, configurations) = try await compare(
      ["current", "extraction-model=gpt-4o-mini"], root: root
    ) {
      _ in engine(findingIt: true)
    }

    #expect(run.exit == 2)
    #expect(configurations.isEmpty)
    #expect(run.errors.joined().contains("gpt-4o-mini"))
  }

  @Test func aGoldenComparisonRefusesUnreviewedGoldNotesAndNeverAsksForAnEngine() async throws {
    let unreviewed = EvalFixture.gold(
      commitment: "Send Lan the deck.", mustMention: ["deck"], reviewed: false)
    let root = try EvalFixture.root(dev: golds(), golden: ["memo-x": unreviewed])
    let (run, configurations) = try await compare(
      ["current", "keywords=off", "--set", "golden"], root: root
    ) {
      _ in engine(findingIt: true)
    }

    #expect(run.exit == 2)
    #expect(configurations.isEmpty)
    #expect(run.errors.joined().contains("not reviewed"))
    #expect(!run.errors.joined().contains("memo-x"))
  }

  @Test func aGoldenComparisonRecordsBothSystemsAndTheDifferenceWithoutFixtureNames() async throws {
    let gold = EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"])
    let goldenNames = (0..<6).map { "memo-secret\($0)" }
    let root = try EvalFixture.root(
      dev: golds(), golden: Dictionary(uniqueKeysWithValues: goldenNames.map { ($0, gold) }))
    let right = EvalFixture.draft(commitment: "Send Lan the deck.")
    let wrong = NoteDraft(title: "t", oneLiner: "o", mode: .memo, items: [], segments: [])
    let results = scratch()

    let (run, _) = try await compare(
      ["current", "keywords=off", "--set", "golden", "--runs", "2"], root: root, results: results
    ) { _ in
      ScriptedEngine(drafts: Dictionary(uniqueKeysWithValues: goldenNames.map { ($0, right) }))
    }

    #expect(run.exit == 0, "\(run.errors)")
    let files = try FileManager.default.contentsOfDirectory(atPath: results.path()).sorted()
    #expect(
      files == ["golden-compare-20261214T020000Z.json", "golden-compare-20261214T020000Z.md"])
    let json = try String(contentsOf: results.appending(path: files[0]), encoding: .utf8)
    #expect(!json.contains("secret"))
    #expect(!run.text.contains("secret"))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      ComparisonRecord.self, from: Data(contentsOf: results.appending(path: files[0])))
    #expect(record.a.description.keywords && !record.b.description.keywords)
    #expect(record.comparison.fixtures == 6)
    #expect(record.comparison.runsA == 2)
    #expect(record.a.judge == record.b.judge)
    #expect(record.a.judge?.model == "known-judge")
    #expect(record.a.judge?.calibration.passesGate == true)
    #expect(run.text.contains("Judge calibration"))
    _ = wrong
  }

  @Test func aGoldenComparisonRefusesAJudgeBelowTheGateBeforeAnyFixtureRuns() async throws {
    let results = scratch()
    let root = try EvalFixture.root(dev: [:], golden: golds())
    let (run, configurations) = try await compare(
      ["current", "keywords=off", "--set", "golden"], root: root, results: results,
      judge: KnownJudge(wrong: KnownJudge.belowTheGate)
    ) { _ in engine(findingIt: true) }

    #expect(run.exit == 2)
    #expect(run.errors.joined().contains("a golden run needs at least 90.0% and 0.8"))
    #expect(configurations.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: results.path()))
  }

  @Test func oneJudgeJudgesBothSystems() async throws {
    let judge = KnownJudge()
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let (run, _) = try await compare(
      ["current", "keywords=off", "--runs", "1"], root: root, judge: judge
    ) { _ in engine(findingIt: true) }

    #expect(run.exit == 0, "\(run.errors)")
    let calibration = try CalibrationSet.bundled(.heldOut).items.count
    // 8 fixtures x 2 Notes (end to end, on the reference) x 2 systems.
    #expect(await judge.itemPairs.count == calibration + 8 * 2 * 2)
    #expect(run.text.contains("Judge cost"))
  }

  @Test func aSingleRunPrintsTheIntervalAndWhatTheSetCanResolve() async throws {
    let root = try EvalFixture.root(dev: golds(), golden: [:])
    let options = try EvalOptions(["--fixtures", root.path(), "--runs", "3"])
    var transcript = Transcript()
    transcript.exit = await EvalCommand(
      options: options, engine: "Scripted", configuration: .current, now: { instant }
    ).run(
      makeEngine: { engine(findingIt: true) }, makeJudge: { KnownJudge() },
      print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })

    let recall = try #require(transcript.lines.first { $0.hasPrefix("Commitment recall") })
    #expect(recall.contains("95% CI [100.0%, 100.0%]"))
    #expect(recall.contains("run SD 0.0%"))
    #expect(
      transcript.text.contains("Minimum detectable difference between two systems on 8 fixtures"))
  }
}
