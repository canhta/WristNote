import EngineKit
import Foundation
import NoteKit
import TestScratch
import Testing

@testable import EvalKit

@Suite struct CassetteTests {
  struct Transcript {
    var lines: [String] = []
    var errors: [String] = []
    var exit: Int32 = 0
    var text: String { lines.joined(separator: "\n") }
  }

  private func scratch() -> URL {
    TestScratch.path("eval-cassettes")
  }

  /// A draft whose Commitment has every kind of spoken due date in its Items.
  private func draftWithDueDates() -> NoteDraft {
    func item(_ due: SpokenDate?) -> DraftItem {
      DraftItem(
        kind: .commitment, text: "Send Lan the deck.", wristText: "Send deck", owner: .named("Lan"),
        due: due, confidence: 0.8, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0),
        quote: "I will")
    }
    return NoteDraft(
      title: "t", oneLiner: "o", mode: .memo,
      items: [
        item(nil), item(.date(year: nil, month: 3, day: 31)),
        item(.date(year: 2027, month: 1, day: 5)), item(.daysAfterRecording(14)),
        item(.weekday(6, weeksAhead: 1)), item(.ambiguous),
      ],
      segments: [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 1000, text: "I will send Lan the deck."
        )
      ],
      flags: [DraftFlag(markIndex: 0, summary: "s")])
  }

  private func record(
    _ arguments: [String], root: URL, cassettes: URL, engine: any Engine,
    judge: any Judge = KnownJudge()
  ) async throws -> Transcript {
    let options = try EvalOptions(
      arguments + [
        "--fixtures", root.path(), "--cassettes", cassettes.path(), "--results",
        cassettes.appendingPathExtension("results").path(),
      ])
    var transcript = Transcript()
    transcript.exit = await RecordCommand(
      options: options, engine: "Scripted", configuration: .current
    ).run(
      makeEngine: { engine }, makeJudge: { judge }, print: { transcript.lines.append($0) },
      fail: { transcript.errors.append($0) })
    return transcript
  }

  private func devRoot(_ names: [String]) throws -> URL {
    try EvalFixture.root(
      dev: Dictionary(
        uniqueKeysWithValues: names.map {
          ($0, EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"]))
        }),
      golden: [:])
  }

  @Test func recordingSavesEveryFixtureAndReplayingScoresThemWithoutAudioOrAKey() async throws {
    let root = try devRoot(["memo-a", "memo-b"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": draftWithDueDates(),
      "memo-b": EvalFixture.draft(commitment: "Send Lan the deck."),
    ])
    let live = try await Evaluation(
      fixtures: root.appending(path: "dev"), configuration: .current
    ).run(engine, judge: KnownJudge())

    let run = try await record([], root: root, cassettes: cassettes, engine: engine)

    #expect(run.exit == 0, "\(run.errors)")
    let folder = CassetteFolder(root: cassettes)
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.cassettes.path())
      .sorted()
    #expect(files == ["memo-a.json", "memo-b.json"])
    #expect(run.text.contains("Recorded 2 of 2 fixtures"))
    #expect(run.text.contains("Runtime "))
    let reports = cassettes.appendingPathExtension("results").appending(path: "dev")
    let written = try FileManager.default.contentsOfDirectory(atPath: reports.path())
    #expect(
      written.filter { $0.hasPrefix("dev-") }.count == 2, "a JSON record and a Markdown report")

    // Nothing but the cassettes is left: no audio, no gold.json, no engine.
    try FileManager.default.removeItem(at: root)
    let replayed = try folder.replay()
    #expect(replayed.runs.count == 1)
    let scores = { (report: EvalReport) in
      report.runs[0].results.map { [$0.name: $0.scored?.score] }
    }
    #expect(scores(replayed) == scores(live))
    #expect(
      replayed.runs[0].results.compactMap(\.scored).map(\.draft)
        == live.runs[0].results.compactMap(\.scored).map(\.draft))
    #expect(
      replayed.runs[0].results.compactMap(\.scored).map(\.referenceDraft)
        == live.runs[0].results.compactMap(\.scored).map(\.referenceDraft))
    #expect(
      replayed.runs[0].results.compactMap(\.scored).map(\.usage)
        == live.runs[0].results.compactMap(\.scored).map(\.usage))
  }

  @Test func eachRunIsATakeAndReplayHasOneRunPerTake() async throws {
    let root = try devRoot(["memo-a"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])

    let run = try await record(["--runs", "3"], root: root, cassettes: cassettes, engine: engine)

    #expect(run.exit == 0)
    let cassette = try Cassette.load(
      CassetteFolder(root: cassettes).cassettes.appending(path: "memo-a.json"))
    #expect(cassette.takes.count == 3)
    #expect(try CassetteFolder(root: cassettes).replay().runs.count == 3)
  }

  @Test func aFixtureThatFailedInEveryTakeGetsNoCassetteAndTheRunFails() async throws {
    let root = try devRoot(["memo-a", "memo-b"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])

    let run = try await record([], root: root, cassettes: cassettes, engine: engine)

    #expect(run.exit == 1)
    #expect(run.text.contains("memo-b  FAILED in every take"))
    let files = try FileManager.default.contentsOfDirectory(
      atPath: CassetteFolder(root: cassettes).cassettes.path())
    #expect(files == ["memo-a.json"])
  }

  @Test func theGoldenSetIsNeverRecordedAndNoEngineIsAsked() async throws {
    let root = try devRoot(["memo-a"])
    let cassettes = scratch()
    let options = try EvalOptions(
      ["--set", "golden", "--fixtures", root.path(), "--cassettes", cassettes.path()])
    var errors: [String] = []

    let exit = await RecordCommand(
      options: options, engine: "Scripted", configuration: .current
    ).run(
      makeEngine: {
        Issue.record("an Engine was made for the golden set")
        return ScriptedEngine(drafts: [:])
      }, makeJudge: { KnownJudge() }, print: { _ in }, fail: { errors.append($0) })

    #expect(exit == 2)
    #expect(errors.joined().contains("ADR-0008"))
    #expect(!FileManager.default.fileExists(atPath: cassettes.path()))
  }

  @Test func theReportOfARecordingNamesTheLanguageAppleTranscribedIn() async throws {
    let root = try devRoot(["memo-a"])
    let results = scratch()
    let options = try EvalOptions([
      "--transcribe-with", "apple", "--spoken-language", "vi", "--fixtures", root.path(),
      "--cassettes", scratch().path(), "--results", results.path(),
    ])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])

    let exit = await RecordCommand(
      options: options, engine: "Scripted", configuration: try options.configuration()
    ).run(
      makeEngine: { engine }, makeJudge: { KnownJudge() }, print: { _ in }, fail: { _ in })

    #expect(exit == 0)
    let folder = results.appending(path: "dev")
    let file = try #require(
      try FileManager.default.contentsOfDirectory(atPath: folder.path()).first {
        $0.hasSuffix(".json")
      })
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(
      RunRecord.self, from: Data(contentsOf: folder.appending(path: file)))
    #expect(record.description.languages == ["vi"])
  }

  @Test func aCassetteCarriesTheGoldNoteItWasScoredAgainstSoEditingAFixtureDoesNotMoveIt()
    async throws
  {
    let root = try devRoot(["memo-a"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])
    _ = try await record([], root: root, cassettes: cassettes, engine: engine)
    let before = try CassetteFolder(root: cassettes).replay()

    try Data("{}".utf8).write(to: root.appending(path: "dev/memo-a/gold.json"))

    #expect(try CassetteFolder(root: cassettes).replay().runs[0].scores == before.runs[0].scores)
  }

  /// A judge that says yes to every pair it is asked about.
  struct LenientJudge: Judge {
    let model = "lenient"
    func sameItem(gold: String, predicted: String) -> JudgeVerdict {
      JudgeVerdict(reason: "same", pass: true)
    }
    func answers(_ question: GoldQuestion, in note: String) -> JudgeVerdict {
      JudgeVerdict(reason: "answered", pass: true)
    }
    func adheres(_ check: AdherenceCheck) -> AdherenceVerdict {
      AdherenceVerdict(reason: "present", present: true, pass: true)
    }
    func cost() -> Decimal { 0 }
  }

  @Test func aCassetteKeepsTheJudgesVerdictsAndReplaysJudgedMatchingOffline() async throws {
    var gold = EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck", "friday"])
    gold.questions = [GoldQuestion(question: "What do I send Lan?", answer: "The deck.")]
    let root = try EvalFixture.root(dev: ["memo-a": gold], golden: [:])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let run = try await record(
      [], root: root, cassettes: cassettes, engine: engine, judge: LenientJudge())

    #expect(run.exit == 0, "\(run.errors)")
    #expect(run.text.contains("Judge calibration"))
    let folder = CassetteFolder(root: cassettes)
    let cassette = try #require(try Cassette.load(folder: folder.cassettes).first)
    let book = try #require(cassette.verdicts)
    #expect(book.model == "lenient")
    // Only this fixture's verdicts: no calibration pair.
    #expect(book.items.allSatisfy { $0.gold == "Send Lan the deck." })
    #expect(book.answers.map(\.question) == ["What do I send Lan?"])
    // The keyword rule wants "friday"; the recorded judge said yes.
    try FileManager.default.removeItem(at: root)
    let score = try #require(try folder.replay().runs[0].results.first?.scored?.score)
    #expect(score.endToEnd.counts(of: .commitment).recall == 1)
    #expect(score.faithfulness == FaithfulnessCounts(questions: 1, answered: 1))
  }

  @Test func aCassetteKeepsTheMarksTheEngineWasGivenAndReplaysTheirFlagsOffline() async throws {
    var gold = EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])
    gold.marks = [
      GoldMark(milliseconds: 1000, flag: GoldFlag(text: "The deck.", mustMention: ["deck"])),
      GoldMark(milliseconds: 90_000),
    ]
    let root = try EvalFixture.root(dev: ["memo-a": gold], golden: [:])
    let cassettes = scratch()
    let base = EvalFixture.draft(commitment: "Send Lan the deck.")
    let engine = ScriptedEngine(drafts: [
      "memo-a": NoteDraft(
        title: "t", oneLiner: "o", mode: .memo, items: base.items, segments: base.segments,
        flags: [DraftFlag(markIndex: 0, summary: "Send the deck to Lan.")])
    ])

    let run = try await record([], root: root, cassettes: cassettes, engine: engine)

    #expect(run.exit == 0, "\(run.errors)")
    let folder = CassetteFolder(root: cassettes)
    let cassette = try #require(try Cassette.load(folder: folder.cassettes).first)
    #expect(cassette.markContexts == [MarkContext(index: 0, milliseconds: 1000, segmentIDs: [0])])
    try FileManager.default.removeItem(at: root)
    let score = try #require(try folder.replay().runs[0].results.first?.scored?.score)
    let marks = try #require(score.marks)
    #expect(marks.counts.flaggedOnce == 1)
    #expect(marks.counts.quietUnflagged == 1)
    #expect(marks.counts.flagsInWindow == 1)
  }

  @Test func aCassetteOfAFixtureWithoutMarksHasNoMarkContexts() async throws {
    let root = try devRoot(["memo-a"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])

    _ = try await record([], root: root, cassettes: cassettes, engine: engine)

    let file = CassetteFolder(root: cassettes).cassettes.appending(path: "memo-a.json")
    #expect(!(try String(contentsOf: file, encoding: .utf8)).contains("markContexts"))
  }

  @Test func aCassetteRecordedWithoutTheJudgeReplaysByTheKeywordRule() async throws {
    let root = try devRoot(["memo-a"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])

    _ = try await record(["--no-judge"], root: root, cassettes: cassettes, engine: engine)

    let folder = CassetteFolder(root: cassettes)
    #expect(try Cassette.load(folder: folder.cassettes).first?.verdicts == nil)
    let score = try #require(try folder.replay().runs[0].results.first?.scored?.score)
    #expect(score.endToEnd.counts(of: .commitment).recall == 1)
    #expect(score.faithfulness == nil)
  }

  @Test func aReplayThatNeedsAVerdictTheCassetteLacksFails() {
    let gold = EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])
    let draft = EvalFixture.draft(commitment: "Send the deck to Lan.")
    #expect(throws: VerdictBook.Unrecorded.self) {
      try Judgement.recorded(
        gold: gold, made: draft, reference: draft, book: VerdictBook(model: "empty"))
    }
  }

  @Test func aCassetteFromAnotherSchemaIsRefused() throws {
    let folder = scratch()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "memo-a.json")
    try Data(#"{"schema": 9}"#.utf8).write(to: file)
    #expect(throws: (any Error).self) { try Cassette.load(file) }
  }

  @Test func cassettesWithDifferentNumbersOfTakesAreRefused() async throws {
    let root = try devRoot(["memo-a", "memo-b"])
    let cassettes = scratch()
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck."),
      "memo-b": EvalFixture.draft(commitment: "Send Lan the deck."),
    ])
    _ = try await record(["--runs", "2"], root: root, cassettes: cassettes, engine: engine)
    _ = try await record(
      ["--runs", "1", "--filter", "kind=memo", "--sample", "1"], root: root, cassettes: cassettes,
      engine: engine)

    #expect(throws: Replay.UnevenTakes.self) { try CassetteFolder(root: cassettes).replay() }
  }

  @Test func anEmptyCassetteFolderSaysHowToRecord() {
    #expect(throws: CassetteFolder.NoCassettes.self) {
      try CassetteFolder(root: scratch()).replay()
    }
  }
}

@Suite struct BaselineTests {
  /// Recorded cassettes for two fixtures, one right and one wrong.
  private func recorded() async throws -> CassetteFolder {
    let root = try EvalFixture.root(
      dev: [
        "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"]),
        "memo-b": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"]),
      ], golden: [:])
    let cassettes = TestScratch.path("eval-cassettes")
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck."),
      "memo-b": EvalFixture.draft(commitment: "Water the plants."),
    ])
    let options = try EvalOptions(["--fixtures", root.path(), "--cassettes", cassettes.path()])
    let exit = await RecordCommand(
      options: options, engine: "Scripted", configuration: .current
    ).run(
      makeEngine: { engine }, makeJudge: { KnownJudge() }, print: { _ in }, fail: { _ in })
    #expect(exit == 0)
    return CassetteFolder(root: cassettes)
  }

  @Test func aCassetteIsNeverRecordedFromTheReferenceTranscript() async throws {
    let root = try EvalFixture.root(
      dev: ["memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])],
      golden: [:])
    let options = try EvalOptions([
      "--fixtures", root.path(), "--transcription", "reference", "--cassettes",
      TestScratch.path("c").path(),
    ])
    var failure = ""
    var engineMade = false
    let exit = await RecordCommand(options: options, engine: "Scripted", configuration: .current)
      .run(
        makeEngine: {
          engineMade = true
          return ScriptedEngine(drafts: [:])
        }, makeJudge: { KnownJudge() }, print: { _ in }, fail: { failure = $0 })

    #expect(exit == 2)
    #expect(!engineMade)
    #expect(failure.contains("--transcription reference"))
  }

  @Test func recordingWritesABaselineThatTheCassettesStillScoreTo() async throws {
    let folder = try await recorded()

    let baseline = try Baseline.load(folder.baseline)
    let scored = Baseline(report: try folder.replay())

    #expect(scored.differences(from: baseline) == [])
    #expect(baseline.fixtures.keys.sorted() == ["memo-a", "memo-b"])
    #expect(baseline.fixtures["memo-a"]?[Metric.commitmentRecall.rawValue] == 1)
    #expect(baseline.fixtures["memo-b"]?[Metric.commitmentRecall.rawValue] == 0)
    #expect(baseline.aggregate[Metric.commitmentRecall.rawValue] == 0.5)
  }

  @Test func aChangeToHowACassetteScoresIsCaughtUntilTheBaselineIsRewritten() async throws {
    let folder = try await recorded()
    let recorded = try Baseline.load(folder.baseline)

    // A scorer that matched differently: the recorded judge now refuses the
    // pair it accepted.
    let file = folder.cassettes.appending(path: "memo-a.json")
    var text = try String(contentsOf: file, encoding: .utf8)
    #expect(text.contains(#""pass":true"#))
    text = text.replacingOccurrences(of: #""pass":true"#, with: #""pass":false"#)
    try text.write(to: file, atomically: true, encoding: .utf8)

    let differences = Baseline(report: try folder.replay()).differences(from: recorded)
    #expect(!differences.isEmpty)
    #expect(differences.contains { $0.hasPrefix("memo-a commitmentRecall: baseline 1.0") })
    #expect(differences.contains { $0.hasPrefix("total commitmentRecall") })
    #expect(!differences.contains { $0.hasPrefix("memo-b ") })

    try folder.rewriteBaseline()
    #expect(
      Baseline(report: try folder.replay()).differences(from: try Baseline.load(folder.baseline))
        == [])
  }

  @Test func aCassetteWithoutABaselineEntryAndABaselineEntryWithoutACassetteAreBothCaught()
    async throws
  {
    let folder = try await recorded()
    var recorded = try Baseline.load(folder.baseline)
    recorded = Baseline(
      fixtures: recorded.fixtures.filter { $0.key != "memo-b" }
        .merging(["memo-gone": [:]]) { $1 },
      aggregate: recorded.aggregate)

    let differences = Baseline(report: try folder.replay()).differences(from: recorded)
    #expect(differences.contains("memo-b: has a cassette but no baseline"))
    #expect(differences.contains("memo-gone: in the baseline but has no cassette"))
  }
}

/// The offline regression test CI runs: the committed cassettes, scored by
/// today's scorer, must give the committed baseline (ADR-0009). When it fails,
/// the scorer changed what a recorded response scores. Check the change is
/// meant, run `swift run --package-path Eval eval baseline`, and commit the
/// new baseline.json with the change.
@Suite struct CommittedCassetteTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Cassettes", directoryHint: .isDirectory)
  private static let cassettes = CassetteFolder(root: root)
  private static let templateCassettes = CassetteFolder(root: root, set: .templates)

  private func check(_ folder: CassetteFolder) throws {
    let baseline = try Baseline.load(folder.baseline)
    let scored = Baseline(report: try folder.replay())

    let differences = scored.differences(from: baseline)
    #expect(
      differences.isEmpty,
      "Scores moved without the baseline. If the scorer change is meant, run `swift run --package-path Eval eval baseline --set \(folder.set.rawValue)` and commit \(folder.baseline.lastPathComponent) with it.\n\(differences.joined(separator: "\n"))"
    )
  }

  @Test func theCommittedCassettesScoreAsTheBaselineSays() throws {
    try check(Self.cassettes)
  }

  @Test func theCommittedTemplateCassettesScoreAsTheirBaselineSays() throws {
    try check(Self.templateCassettes)
  }

  @Test func everyCassetteIsSmall() throws {
    let files = try FileManager.default.contentsOfDirectory(
      at: Self.cassettes.cassettes, includingPropertiesForKeys: [.fileSizeKey])
    #expect(!files.isEmpty)
    for file in files {
      let bytes = try #require(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
      #expect(bytes < 150_000, "\(file.lastPathComponent) is \(bytes) bytes")
    }
  }

  @Test func theCassettesHoldOneTakeEach() throws {
    for cassette in try Cassette.load(folder: Self.cassettes.cassettes) {
      #expect(cassette.takes.count == 1, "\(cassette.fixture)")
    }
  }
}
