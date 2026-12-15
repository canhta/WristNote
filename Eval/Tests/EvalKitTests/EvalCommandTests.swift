import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

@Suite struct EvalOptionsTests {
  @Test func theDevSetIsTheDefault() throws {
    let options = try EvalOptions([])
    #expect(options.fixtureSet == .dev)
    #expect(try options.fixtures().lastPathComponent == "dev")
    #expect(try options.fixtures().deletingLastPathComponent().lastPathComponent == "Fixtures")
    #expect(options.results.lastPathComponent == "Results")
  }

  @Test func theDevSetIsTheFolderUnderTheFixturesRoot() throws {
    let options = try EvalOptions(["--fixtures", "/tmp/root"])
    #expect(try options.fixtures().path() == "/tmp/root/dev/")
  }

  private func envFile(_ text: String) throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(
      path: "eval-\(UUID().uuidString).env")
    try Data(text.utf8).write(to: file)
    return file
  }

  @Test func theGoldenSetIsTheFolderGivenWithGolden() throws {
    let options = try EvalOptions([
      "--set", "golden", "--golden", "/private/golden-set", "--env", "/nonexistent.env",
    ])
    #expect(options.fixtureSet == .golden)
    #expect(try options.fixtures().path() == "/private/golden-set/")
  }

  @Test func withoutTheFlagTheGoldenSetIsTheFolderTheEnvFileNames() throws {
    let env = try envFile("OPENAI_API_KEY=sk-test\nWRISTNOTE_GOLDEN_DIR=\"/private/from-env\"\n")
    let options = try EvalOptions(["--set", "golden", "--env", env.path()])
    #expect(try options.fixtures().path() == "/private/from-env/")
  }

  @Test func theGoldenFlagWinsOverTheEnvFile() throws {
    let env = try envFile("WRISTNOTE_GOLDEN_DIR=/private/from-env\n")
    let options = try EvalOptions([
      "--set", "golden", "--env", env.path(), "--golden", "/private/flag",
    ])
    #expect(try options.fixtures().path() == "/private/flag/")
  }

  @Test func aGoldenRunWithNoFolderNamedIsAClearError() throws {
    let env = try envFile("OPENAI_API_KEY=sk-test\n")
    for options in [
      try EvalOptions(["--set", "golden", "--env", env.path()]),
      try EvalOptions(["--set", "golden", "--env", "/nonexistent.env"]),
    ] {
      #expect(throws: EvalOptions.NoGoldenFolder.self) { try options.fixtures() }
    }
    let message = EvalOptions.NoGoldenFolder(envFile: env.path()).description
    #expect(message.contains("--golden"))
    #expect(message.contains("WRISTNOTE_GOLDEN_DIR"))
    #expect(message.contains("outside the repository"))
  }

  @Test func theGoldenFlagNeedsAFolder() {
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--set", "golden", "--golden"]) }
  }

  @Test func anUnknownSetIsAUsageError() {
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--set", "test"]) }
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--set"]) }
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
    _ arguments: [String], root: URL, results: URL, engine: any Engine
  ) async throws -> Transcript {
    let options = try EvalOptions(
      arguments + [
        "--fixtures", root.path(), "--golden", root.appending(path: "golden").path(),
        "--results", results.path(),
      ])
    var transcript = Transcript()
    let command = EvalCommand(
      options: options, engine: "Scripted", configuration: .current, now: { instant })
    transcript.exit = await command.run(
      makeEngine: { engine },
      print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })
    return transcript
  }

  private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "eval-results-\(UUID().uuidString)")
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
    #expect(run.text.contains("memo-dev  mode memo  Commitments 1/1"))
    #expect(run.text.contains("transcript [0] I will send the deck."))
    #expect(run.text.contains("Send the deck to Lan."))
    #expect(run.text.contains("Set: dev"))
  }

  @Test func aDevRunWritesNoResultsFile() async throws {
    let results = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-dev": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    _ = try await run([], root: try twoSets(), results: results, engine: engine)

    #expect(!FileManager.default.fileExists(atPath: results.path()))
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
    #expect(run.text.contains("Hallucinated Items"))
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
      "--set", "golden", "--golden", root.appending(path: "golden").path(),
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
      .run(makeEngine: { engine }, print: { _ in }, fail: { _ in })

    #expect(exit == 0)
  }

  @Test func aGoldenRunWithAFailedFixtureDoesNotNameItOrItsError() async throws {
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(commitment: "Call the dentist.")
    ])

    let run = try await run(
      ["--set", "golden"], root: try twoSets(), results: scratch(), engine: engine)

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

    let files = try FileManager.default.contentsOfDirectory(atPath: results.path())
    #expect(files == ["golden-20261214T020000Z.json"])
    #expect(run.text.contains("golden-20261214T020000Z.json"))

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      GoldenRunRecord.self,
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
    #expect(record.aggregate.commitmentRecall.perRun == [0.5, 0.5])
    #expect(record.groups["meeting"]?.commitmentRecall.perRun == [0, 0])
    #expect(record.groups["memo"]?.commitmentRecall.perRun == [1, 1])
    #expect(record.cost != nil)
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
        "--golden", try twoSets().appending(path: "golden").path(), "--results", results.path(),
      ])
    let engine = ScriptedEngine(drafts: [
      "memo-zulu": EvalFixture.draft(commitment: "Call the dentist."),
      "meeting-yankee": EvalFixture.draft(commitment: "Book the room."),
    ])
    var lines: [String] = []

    _ = await EvalCommand(
      options: options, engine: "Scripted", configuration: try options.configuration(),
      now: { instant }
    ).run(makeEngine: { engine }, print: { lines.append($0) }, fail: { _ in })

    let file = try #require(
      try FileManager.default.contentsOfDirectory(atPath: results.path()).first)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      GoldenRunRecord.self, from: Data(contentsOf: results.appending(path: file)))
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

  @Test func aGoldenRunWithNoFolderSaysWhereToPointItAndAsksForNoEngine() async throws {
    let options = try EvalOptions(["--set", "golden", "--env", "/nonexistent.env"])
    var errors: [String] = []

    let exit = await EvalCommand(options: options, engine: "Scripted", configuration: .current)
      .run(
        makeEngine: {
          Issue.record("the key was read with no golden folder")
          return ScriptedEngine(drafts: [:])
        },
        print: { _ in }, fail: { errors.append($0) })

    #expect(exit == 2)
    #expect(errors.joined().contains("WRISTNOTE_GOLDEN_DIR"))
  }

  @Test func anEmptyGoldenSetSaysSoAndFailsWithoutAskingForAnEngineOrWritingARecord() async throws {
    let results = scratch()
    let root = try EvalFixture.root(
      dev: ["memo-dev": EvalFixture.gold(commitment: "Send the deck.", mustMention: ["deck"])],
      golden: [:])
    let options = try EvalOptions(
      [
        "--set", "golden", "--golden", root.appending(path: "golden").path(), "--results",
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
      print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })

    #expect(transcript.exit != 0)
    let message = transcript.errors.joined(separator: "\n")
    #expect(message.contains("golden set is empty"))
    #expect(message.contains("#9"))
    #expect(!FileManager.default.fileExists(atPath: results.path()))
  }
}
