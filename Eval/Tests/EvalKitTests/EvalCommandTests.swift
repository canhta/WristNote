import EngineKit
import Foundation
import NoteKit
import TestScratch
import Testing

@testable import EvalKit

@Suite struct EvalOptionsTests {
  @Test func theDevSetIsTheDefault() throws {
    let options = try EvalOptions([])
    #expect(options.fixtureSet == .dev)
    #expect(options.fixtures.lastPathComponent == "dev")
    #expect(options.fixtures.deletingLastPathComponent().lastPathComponent == "Fixtures")
    #expect(options.results == nil)
  }

  @Test func theCommandLineWritesItsReportsUnderEvalResultsUnlessToldOtherwise() throws {
    let defaulted = try EvalOptions.commandLine([])
    #expect(defaulted.results?.relativePath == "Eval/Results")
    #expect(try EvalOptions.commandLine(["--results", "/tmp/out"]).results?.path() == "/tmp/out/")
    #expect(try CompareOptions.commandLine(["current", "keywords=off"]).shared.results != nil)
  }

  @Test func theDevSetIsTheFolderUnderTheFixturesRoot() throws {
    let options = try EvalOptions(["--fixtures", "/tmp/root"])
    #expect(options.fixtures.path() == "/tmp/root/dev/")
  }

  @Test func theGoldenSetIsTheFolderUnderTheFixturesRoot() throws {
    let options = try EvalOptions(["--set", "golden", "--fixtures", "/tmp/root"])
    #expect(options.fixtureSet == .golden)
    #expect(options.fixtures.lastPathComponent == "golden")
    #expect(options.fixtures.deletingLastPathComponent().path() == "/tmp/root/")
  }

  @Test func goldenRefusesShowItemsInEitherOrder() throws {
    #expect(throws: EvalOptions.ShowItemsOnGolden.self) {
      try EvalOptions(["--set", "golden", "--show-items"])
    }
    #expect(throws: EvalOptions.ShowItemsOnGolden.self) {
      try EvalOptions(["--show-items", "--set", "golden"])
    }
    #expect(try EvalOptions(["--set", "dev", "--show-items"]).showItems)
  }

  @Test func freshAndStandardAreOffUnlessAskedFor() throws {
    let plain = try EvalOptions([])
    #expect(!plain.fresh && !plain.standard)
    let asked = try EvalOptions(["--fresh", "--standard"])
    #expect(asked.fresh && asked.standard)
    let savings = InferenceSetup.Savings(options: asked)
    #expect(savings.fresh && !savings.flex)
    #expect(InferenceSetup.Savings(options: plain).flex)
  }

  @Test func onlyAGoldenRunKeepsNoVerdictOnDisk() throws {
    #expect(
      InferenceSetup.Savings(options: try EvalOptions(["--set", "golden"])).verdictDirectory == nil)
    #expect(InferenceSetup.Savings(options: try EvalOptions([])).verdictDirectory != nil)
    #expect(
      InferenceSetup.Savings(options: try EvalOptions(["--set", "templates"])).verdictDirectory
        != nil)
  }

  @Test func theJudgeIsOnUnlessTurnedOffAndGoldenRefusesToTurnItOff() throws {
    #expect(try EvalOptions([]).judge)
    #expect(try !EvalOptions(["--no-judge"]).judge)
    #expect(throws: EvalOptions.JudgeOffOnGolden.self) {
      try EvalOptions(["--set", "golden", "--no-judge"])
    }
    #expect(throws: EvalOptions.JudgeOffOnGolden.self) {
      try EvalOptions(["--no-judge", "--set", "golden"])
    }
  }

  @Test func withoutFlagsTheConfigurationIsTheAppsOwn() throws {
    #expect(try EvalOptions([]).configuration() == ModelConfiguration.current)
  }

  @Test func anExtractionModelAndReasoningEffortChooseTheCandidateForTheRun() throws {
    let options = try EvalOptions([
      "--extraction-model", "gpt-6-luna", "--reasoning-effort", "none",
    ])
    let configuration = try options.configuration()

    #expect(configuration.memoExtraction?.id == "gpt-6-luna")
    #expect(configuration.longExtraction?.id == "gpt-6-luna")
    #expect(configuration.extractionReasoningEffort == .off)
  }

  @Test func anExtractionModelAloneKeepsTheAppsReasoningEffort() throws {
    let configuration = try EvalOptions(["--extraction-model", "gpt-5.6-luna"]).configuration()

    #expect(configuration.memoExtraction?.id == "gpt-5.6-luna")
    #expect(
      configuration.extractionReasoningEffort
        == ModelConfiguration.current.extractionReasoningEffort)
  }

  @Test func aReasoningEffortAloneAppliesToTheConfiguredModel() throws {
    let configuration = try EvalOptions(["--reasoning-effort", "high"]).configuration()
    #expect(configuration.memoExtraction == ModelConfiguration.current.memoExtraction)
    #expect(configuration.extractionReasoningEffort == .high)
  }

  @Test func aModelThatIsNotAConfiguredCandidateIsRefused() throws {
    let options = try EvalOptions(["--extraction-model", "gpt-4o-mini"])
    #expect(throws: ModelConfiguration.UnknownExtractionModel.self) { try options.configuration() }
  }

  @Test func anUnknownReasoningEffortIsAUsageError() {
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--reasoning-effort", "extreme"]) }
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--extraction-model"]) }
  }
}

@Suite struct EvalCommandTests {
  /// What a run printed, and how it ended.
  struct Transcript {
    var lines: [String] = []
    var errors: [String] = []
    var exit: Int32 = 0
    var text: String { lines.joined(separator: "\n") }
  }

  private let instant = Date(timeIntervalSince1970: 1_797_213_600)  // 2026-12-14T02:00:00Z

  private func run(
    _ arguments: [String], root: URL, results: URL, engine: any Engine,
    judge: KnownJudge = KnownJudge()
  ) async throws -> Transcript {
    let options = try EvalOptions(
      arguments + [
        "--fixtures", root.path(), "--results", results.path(),
      ])
    var transcript = Transcript()
    let command = EvalCommand(
      options: options, engine: "Scripted", configuration: .current, now: { instant })
    transcript.exit = await command.run(
      makeEngine: { engine }, makeJudge: { judge },
      print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })
    return transcript
  }

  private func scratch() -> URL {
    TestScratch.path("eval-results")
  }

  private func twoSets() throws -> URL {
    try EvalFixture.root(
      dev: ["memo-dev": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])],
      golden: [
        "memo-zulu": EvalFixture.gold(
          commitment: "Call the dentist.", mustMention: ["dentist"], language: .mixed),
        "meeting-yankee": EvalFixture.gold(
          commitment: "Book the room.", mustMention: ["room"], mode: .meeting,
          language: .accentedEnglish),
      ])
  }

  @Test func aDevRunScoresTheDevFixturesAndShowsEachOneWithItsItems() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(
        commitment: "Send the deck to Lan.", transcript: "I will send the deck.")
    ])

    let run = try await run(
      ["--show-items"], root: try twoSets(), results: scratch(), engine: engine)

    #expect(run.exit == 0)
    #expect(run.text.contains("memo-dev  mode memo  WER "))
    #expect(run.text.contains("Commitments 1/1"))
    #expect(run.text.contains("F1 100.0% (ref 100.0%)"))
    #expect(run.text.contains("transcript [0] I will send the deck."))
    #expect(run.text.contains("Send the deck to Lan."))
    #expect(run.text.contains("Note on reference"))
    #expect(run.text.contains("Set: dev"))
  }

  @Test func aRunGivenNoResultsFolderWritesNoReportAnywhere() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])
    let options = try EvalOptions(["--fixtures", try twoSets().path()])
    var lines: [String] = []

    let exit = await EvalCommand(options: options, engine: "Scripted", configuration: .current)
      .run(
        makeEngine: { engine }, makeJudge: { KnownJudge() }, print: { lines.append($0) },
        fail: { _ in })

    #expect(exit == 0)
    #expect(!lines.contains { $0.hasPrefix("Recorded") })
  }

  @Test func aDevRunWritesItsRecordAndMarkdownReportUnderResultsDev() async throws {
    let results = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let run = try await run([], root: try twoSets(), results: results, engine: engine)

    let folder = results.appending(path: "dev")
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path()).sorted()
    #expect(files == ["dev-20261214T020000Z.json", "dev-20261214T020000Z.md"])
    #expect(run.text.contains("Recorded dev-20261214T020000Z.json"))
    let report = try String(contentsOf: folder.appending(path: files[1]), encoding: .utf8)
    #expect(report.contains("# Eval report: dev"))
    #expect(report.contains("## Worst fixtures"))
    #expect(report.contains("## Judge calibration"))
    #expect(report.contains("judge-heldout"))
  }

  @Test func aGoldenRunPrintsScoresPerKindAndInTotalAndNothingAboutAnyFixture() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(
        commitment: "Call the dentist about quokkas.", transcript: "TRANSCRIPT-MARKER"),
      "meeting-yankee": EvalFixture.draft(
        commitment: "Order pizza.", transcript: "TRANSCRIPT-MARKER"),
    ])

    let run = try await run(
      ["--set", "golden"], root: try twoSets(), results: scratch(), engine: engine)

    #expect(run.exit == 0)
    #expect(run.text.contains("Set: golden (2 fixtures)"))
    #expect(run.text.contains("meeting:"))
    #expect(run.text.contains("memo:"))
    #expect(run.text.contains("Commitment recall"))
    #expect(run.text.contains("Critical errors/h"))
    #expect(run.text.contains("Unsupported Items"))
    for hidden in ["zulu", "yankee", "quokkas", "pizza", "TRANSCRIPT", "dentist", "mode "] {
      #expect(!run.text.contains(hidden), "golden output leaked \(hidden)")
    }
  }

  @Test func aGoldenRunRefusesAGoldNoteNotYetReviewedAndNamesNoFixture() async throws {
    let root = try EvalFixture.root(
      dev: [:],
      golden: [
        "memo-zulu": EvalFixture.gold(commitment: "Call the dentist.", mustMention: ["dentist"]),
        "meeting-yankee": EvalFixture.gold(
          commitment: "Book the room.", mustMention: ["room"], mode: .meeting, reviewed: false),
      ])
    let options = try EvalOptions([
      "--set", "golden", "--fixtures", root.path(),
    ])
    var transcript = Transcript()
    var madeEngine = false

    transcript.exit = await EvalCommand(
      options: options, engine: "Scripted", configuration: .current
    ).run(
      makeEngine: {
        madeEngine = true
        return ScriptedEngine(drafts: [:])
      },
      makeJudge: { KnownJudge() },
      print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })

    #expect(transcript.exit == 2)
    #expect(!madeEngine)
    #expect(
      transcript.errors.joined().contains("1 of 2 gold Notes in the golden set are not reviewed"))
    #expect(!transcript.errors.joined().contains("yankee"))
    #expect(transcript.lines.isEmpty)
  }

  @Test func aDevRunTakesAGoldNoteNotYetReviewed() async throws {
    let root = try EvalFixture.root(
      dev: [
        "memo-dev": EvalFixture.gold(
          commitment: "Send Lan the deck.", mustMention: ["deck"], reviewed: false)
      ],
      golden: [:])
    let options = try EvalOptions(["--fixtures", root.path()])
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let exit = await EvalCommand(options: options, engine: "Scripted", configuration: .current)
      .run(makeEngine: { engine }, makeJudge: { KnownJudge() }, print: { _ in }, fail: { _ in })

    #expect(exit == 0)
  }

  @Test func aGoldenRunWithAFailedFixtureDoesNotNameItOrItsError() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(commitment: "Call the dentist.")
    ])

    let run = try await run(
      ["--set", "golden", "--runs", "1"], root: try twoSets(), results: scratch(), engine: engine)

    #expect(run.exit == 1)
    #expect(run.text.contains("1 failed"))
    #expect(!run.text.contains("yankee"))
    #expect(!run.text.contains("rateLimited"))
  }

  @Test func aGoldenRunRecordsItselfWithItsModelsPromptsAndScores() async throws {
    let results = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(commitment: "Call the dentist."),
      "meeting-yankee": EvalFixture.draft(commitment: "Order pizza."),
    ])

    let run = try await run(
      ["--set", "golden", "--runs", "2", "--no-keywords"], root: try twoSets(),
      results: results, engine: engine)

    let files = try FileManager.default.contentsOfDirectory(atPath: results.path()).sorted()
    #expect(files == ["golden-20261214T020000Z.json", "golden-20261214T020000Z.md"])
    #expect(run.text.contains("golden-20261214T020000Z.json"))

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      RunRecord.self,
      from: Data(contentsOf: results.appending(path: files[0])))
    let configuration = ModelConfiguration.current
    #expect(record.date == instant)
    #expect(record.description.engine == "Scripted")
    #expect(record.description.transcriptionModel == configuration.transcription.id)
    #expect(record.description.memoExtractionModel == configuration.memoExtraction?.id)
    #expect(record.description.longExtractionModel == configuration.longExtraction?.id)
    #expect(
      record.description.prompts == [Prompt.noteExtraction.id, Prompt.transcriptionContext.id])
    #expect(!record.description.keywords)
    #expect(record.description.runs == 2)
    #expect(record.fixtures == 2)
    #expect(record.fixturesByKindAndLanguage == ["meeting/accent": 1, "memo/mixed": 1])
    #expect(record.failed == 0)
    #expect(record.aggregate[Metric.commitmentRecall.rawValue]?.perRun == [0.5, 0.5])
    #expect(record.groups["meeting"]?[Metric.commitmentRecall.rawValue]?.perRun == [0, 0])
    #expect(record.groups["memo"]?[Metric.commitmentRecall.rawValue]?.perRun == [1, 1])
    #expect(record.aggregate[Metric.criticalErrorsPerHour.rawValue] != nil)
    #expect(record.aggregate[Metric.syllableErrorRate.rawValue] == nil)
    #expect(record.cost != nil)
    #expect(record.costPerRecordingHour != nil)
    #expect(record.judge?.model == "known-judge")
    #expect(record.judge?.prompts == ["judge-item.v2", "judge-answer.v1", "judge-adherence.v2"])
    #expect(record.judge?.calibrationSet == "judge-heldout.v1")
    #expect(record.judge?.estimates.first?.group == "all")
    #expect(record.judge?.calibration.passesGate == true)
    // The fake reports 1M input tokens, at the judge's $0.10 per million.
    #expect(record.judge?.cost == Decimal(string: "0.1"))
  }

  @Test func everyRunReportsTheJudgesCalibrationBeforeAnyFixture() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])
    let judge = KnownJudge(wrong: 2)

    let run = try await run(
      [], root: try twoSets(), results: scratch(), engine: engine, judge: judge)

    #expect(run.exit == 0)
    let pairs = try CalibrationSet.bundled(.heldOut)
    let total = pairs.items.count + pairs.answers.count
    let calibration = try #require(run.lines.firstIndex { $0.hasPrefix("Judge calibration") })
    let fixture = try #require(run.lines.firstIndex { $0.hasPrefix("memo-dev") })
    #expect(calibration < fixture)
    #expect(run.lines[calibration].contains("held-out split, \(total) pairs"))
    #expect(run.lines[calibration].contains("accuracy"))
    #expect(run.lines[calibration].contains("kappa"))
    #expect(run.text.contains("  change paraphrase "))
    #expect(run.text.contains("  language vi "))
    #expect(run.text.contains("95.0%") || run.text.contains("["))
    #expect(run.text.contains("judge known-judge, prompts judge-item.v2, judge-answer.v1"))
    #expect(run.text.contains("Judge cost          $0.10000"))
    // The judge decided the matches and checked the gold questions.
    #expect(await judge.itemPairs.count > pairs.items.count)
  }

  @Test func aGoldenRunRefusesAJudgeBelowTheGateBeforeAnyFixtureRuns() async throws {
    let results = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(commitment: "Call the dentist."),
      "meeting-yankee": EvalFixture.draft(commitment: "Book the room."),
    ])
    // 6 wrong of the calibration set: accuracy under 0.9.
    let run = try await run(
      ["--set", "golden"], root: try twoSets(), results: results, engine: engine,
      judge: KnownJudge(wrong: KnownJudge.belowTheGate))

    #expect(run.exit == 2)
    #expect(run.errors.joined().contains("a golden run needs at least 90.0% and 0.8"))
    #expect(run.text.contains("golden gate FAILED"))
    #expect(await engine.inputs.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: results.path()))
  }

  @Test func aDevRunGoesOnWithAJudgeBelowTheGateAndNamesNoHeldOutPair() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let run = try await run(
      ["--show-items"], root: try twoSets(), results: scratch(), engine: engine,
      judge: KnownJudge(wrong: KnownJudge.belowTheGate))

    #expect(run.exit == 0)
    #expect(run.text.contains("golden gate FAILED"))
    #expect(!run.text.contains("DISAGREES"))
    #expect(run.text.contains("memo-dev"))
  }

  @Test func withoutTheJudgeItemsMatchByKeywordAndNoJudgeIsMade() async throws {
    let root = try twoSets()
    let options = try EvalOptions(["--no-judge", "--fixtures", root.path()])
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])
    var lines: [String] = []

    let exit = await EvalCommand(options: options, engine: "Scripted", configuration: .current)
      .run(
        makeEngine: { engine },
        makeJudge: {
          Issue.record("a judge was made with --no-judge")
          return KnownJudge()
        },
        print: { lines.append($0) }, fail: { _ in })

    #expect(exit == 0)
    let text = lines.joined(separator: "\n")
    #expect(text.contains("judge off: Items match by the keyword rule"))
    #expect(!text.contains("Judge calibration"))
    #expect(!text.contains("Questions answered"))
    #expect(text.contains("Commitment recall"))
  }

  @Test func theRecordHoldsNoFixtureNamesNoItemsAndNoTranscript() async throws {
    let results = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(
        commitment: "Call the dentist about quokkas.", transcript: "TRANSCRIPT-MARKER"),
      "meeting-yankee": EvalFixture.draft(commitment: "Order pizza."),
    ])

    _ = try await run(
      ["--set", "golden"], root: try twoSets(), results: results, engine: engine)

    let file = try #require(
      try FileManager.default.contentsOfDirectory(atPath: results.path()).first)
    let json = try String(contentsOf: results.appending(path: file), encoding: .utf8)
    for hidden in ["zulu", "yankee", "quokkas", "pizza", "TRANSCRIPT", "dentist", "deck"] {
      #expect(!json.contains(hidden), "record leaked \(hidden)")
    }
  }

  @Test func aGoldenRunRecordsTheExtractionModelAndReasoningEffortItRanWith() async throws {
    let results = scratch()
    let options = try EvalOptions(
      [
        "--set", "golden", "--extraction-model", "gpt-6-luna", "--reasoning-effort", "low",
        "--fixtures", try twoSets().path(), "--results", results.path(),
      ])
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(commitment: "Call the dentist."),
      "meeting-yankee": EvalFixture.draft(commitment: "Book the room."),
    ])
    var lines: [String] = []

    _ = await EvalCommand(
      options: options, engine: "Scripted", configuration: try options.configuration(),
      now: { instant }
    ).run(
      makeEngine: { engine }, makeJudge: { KnownJudge() }, print: { lines.append($0) },
      fail: { _ in })

    let file = try #require(
      try FileManager.default.contentsOfDirectory(atPath: results.path()).first)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      RunRecord.self, from: Data(contentsOf: results.appending(path: file)))
    #expect(record.description.memoExtractionModel == "gpt-6-luna")
    #expect(record.description.longExtractionModel == "gpt-6-luna")
    #expect(record.description.extractionReasoningEffort == "low")
    #expect(lines.joined(separator: "\n").contains("reasoning effort low"))
  }

  @Test func theSummaryGivesTheMeanCostAndLatencyOfAFixture() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let run = try await run([], root: try twoSets(), results: scratch(), engine: engine)

    // 1 audio minute x $0.0045 + 1M input tokens x $0.75 for the one fixture.
    #expect(run.text.contains("Per fixture         cost $0.75450"))
  }

  @Test func anEmptyGoldenSetSaysSoAndFailsWithoutAskingForAnEngineOrWritingARecord() async throws {
    let results = scratch()
    let root = try EvalFixture.root(
      dev: ["memo-dev": EvalFixture.gold(commitment: "Send the deck.", mustMention: ["deck"])],
      golden: [:])
    let options = try EvalOptions(
      [
        "--set", "golden", "--fixtures", root.path(), "--results",
        results.path(),
      ])
    var transcript = Transcript()

    transcript.exit = await EvalCommand(
      options: options, engine: "Scripted", configuration: .current, now: { instant }
    ).run(
      makeEngine: {
        Issue.record("the key was read for an empty set")
        return ScriptedEngine(drafts: [:])
      },
      makeJudge: { KnownJudge() },
      print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })

    #expect(transcript.exit != 0)
    let message = transcript.errors.joined(separator: "\n")
    #expect(message.contains("golden set is empty"))
    #expect(message.contains("#9"))
    #expect(!FileManager.default.fileExists(atPath: results.path()))
  }
}
