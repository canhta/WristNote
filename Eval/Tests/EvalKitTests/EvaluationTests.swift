import EngineKit
import Foundation
import NoteKit
import TestScratch
import Testing

@testable import EvalKit

/// An Engine that returns one scripted draft per fixture, known by the folder
/// its Segment audio is in, and remembers what it was given. From the
/// reference transcript it returns the fixture's reference draft (the same
/// draft unless one is scripted) with that transcript as its Segments.
actor ScriptedEngine: Engine {
  private let drafts: [String: NoteDraft]
  private let referenceDrafts: [String: NoteDraft]
  private(set) var inputs: [EngineInput] = []
  private(set) var referenceTranscripts: [[Segment]] = []
  private(set) var referenceInputs: [EngineInput] = []

  init(drafts: [String: NoteDraft], referenceDrafts: [String: NoteDraft] = [:]) {
    self.drafts = drafts
    self.referenceDrafts = referenceDrafts
  }

  static let usage = Usage(
    audioSeconds: 60,
    tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 1_000_000, cachedInput: 0, output: 0)])

  static let referenceUsage = Usage(
    audioSeconds: 0,
    tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 1_000_000, cachedInput: 0, output: 0)])

  private func fixture(of input: EngineInput) -> String? {
    input.segments.first?.audio.deletingLastPathComponent().lastPathComponent
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    inputs.append(input)
    guard let fixture = fixture(of: input), let draft = drafts[fixture] else {
      throw EngineError.rateLimited
    }
    return EngineResult(draft: draft, usage: Self.usage)
  }

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    referenceTranscripts.append(transcript)
    referenceInputs.append(input)
    guard let fixture = fixture(of: input),
      let draft = referenceDrafts[fixture] ?? drafts[fixture]
    else { throw EngineError.rateLimited }
    return EngineResult(draft: draft.withSegments(transcript), usage: Self.referenceUsage)
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    throw EngineError.refused
  }
}

enum EvalFixture {
  /// A fixtures folder with one folder per fixture: gold.json and a short
  /// real AAC audio.m4a.
  static func folder(_ golds: [String: GoldNote], in parent: URL? = nil) throws -> URL {
    let root =
      parent ?? TestScratch.path("eval")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (name, gold) in golds {
      let folder = root.appending(path: name)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      try encoder.encode(gold).write(to: folder.appending(path: "gold.json"))
      try writeTone(seconds: 2, to: folder.appending(path: "audio.m4a"))
    }
    return root
  }

  static func writeTone(seconds: Double, to url: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    process.arguments = [
      "-o", url.path(), "--file-format=m4af", "--data-format=aac",
      "[[slnc \(Int(seconds * 1000))]]",
    ]
    try process.run()
    process.waitUntilExit()
  }

  static func gold(
    commitment: String, mustMention: [String], mode: Mode = .memo, reviewed: Bool = true,
    language: LanguageMix = .english, transcript: String? = nil
  ) -> GoldNote {
    GoldNote(
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      timeZone: "Asia/Ho_Chi_Minh",
      mode: mode,
      language: language,
      vocabulary: ["Lan"],
      reviewed: reviewed,
      transcript: [ReferenceLine(language: .english, text: transcript ?? "I will \(commitment)")],
      items: [
        GoldItem(kind: .commitment, text: commitment, mustMention: mustMention, owner: .me)
      ],
      entities: [GoldEntity(kind: .name, text: "Lan")]
    )
  }

  /// A fixtures root with a `dev` and a `golden` folder, as the CLI reads it.
  static func root(dev: [String: GoldNote], golden: [String: GoldNote]) throws -> URL {
    let root = TestScratch.path("eval")
    _ = try folder(dev, in: root.appending(path: FixtureSet.dev.rawValue))
    _ = try folder(golden, in: root.appending(path: FixtureSet.golden.rawValue))
    return root
  }

  static func draft(commitment: String, transcript: String? = nil) -> NoteDraft {
    NoteDraft(
      title: "t", oneLiner: "o", mode: .memo,
      items: [
        DraftItem(
          kind: .commitment, text: commitment, wristText: commitment, owner: .me, due: nil,
          confidence: 0.9, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0),
          quote: commitment)
      ],
      segments: [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 1000,
          text: transcript ?? "I will \(commitment)")
      ])
  }
}

@Suite struct EvaluationTests {
  @Test func aRunLeavesNoSegmentAudioBehindWhenItEndsOrFails() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])
    ])
    let engine = ScriptedEngine(drafts: ["memo-a": EvalFixture.draft(commitment: "Send the deck.")])
    let scratch = try TestScratch.directory("segments")
    func entries() throws -> [String] {
      try FileManager.default.contentsOfDirectory(atPath: scratch.path(percentEncoded: false))
    }

    _ = try await Evaluation(fixtures: fixtures, configuration: .current, scratch: scratch)
      .run(engine)
    #expect(try entries().isEmpty)

    try Data("not audio".utf8).write(to: fixtures.appending(path: "memo-a/audio.m4a"))
    await #expect(throws: (any Error).self) {
      try await Evaluation(fixtures: fixtures, configuration: .current, scratch: scratch)
        .run(engine)
    }
    #expect(try entries().isEmpty)
  }

  @Test func everyFixtureRunsThroughTheEngineAndIsScoredAndPriced() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"]),
      "memo-b": EvalFixture.gold(commitment: "Call the dentist.", mustMention: ["dentist"]),
    ])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send the deck to Lan."),
      "memo-b": EvalFixture.draft(commitment: "Buy flowers."),
    ])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    #expect(report.runs.count == 1)
    #expect(report.runs[0].results.map(\.name) == ["memo-a", "memo-b"])
    let total = report.runs[0].total
    #expect(total.endToEnd.counts(of: .commitment).recall == 0.5)
    #expect(total.endToEnd.total.f1 == 0.5)
    #expect(total.endToEnd.criticalErrors == 2)
    #expect(total.endToEnd.grounding.unsupported == 0)
    #expect(total.onReference.counts(of: .commitment).recall == 0.5)
    // Per fixture: 1 audio minute x $0.0045 + 1M input tokens x $0.75 to make
    // the Note, and 1M input tokens x $0.75 more to extract from the reference.
    #expect(report.totalCost == Decimal(string: "3.009"))
    #expect(report.meanCostPerFixture == Decimal(string: "0.7545"))

    let inputs = await engine.inputs
    let input = try #require(inputs.first)
    #expect(input.mode == .memo)
    #expect(input.vocabulary == ["Lan"])
    #expect(input.timeZone.identifier == "Asia/Ho_Chi_Minh")
    #expect(input.recordedAt == Date(timeIntervalSince1970: 1_797_213_600))
    #expect((1900...2300).contains(input.durationMilliseconds))
  }

  @Test func theEngineGetsTheMarksThatHaveSpeechAroundThemAndTheirFlagsAreScored() async throws {
    var gold = EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])
    gold.marks = [
      GoldMark(
        milliseconds: 1000, flag: GoldFlag(text: "The deck.", mustMention: ["deck"])),
      GoldMark(milliseconds: 90_000),
    ]
    let fixtures = try EvalFixture.folder(["memo-a": gold])
    var draft = EvalFixture.draft(commitment: "Send Lan the deck.")
    draft = NoteDraft(
      title: draft.title, oneLiner: draft.oneLiner, mode: draft.mode, items: draft.items,
      segments: draft.segments, flags: [DraftFlag(markIndex: 0, summary: "Send the deck to Lan.")])
    let engine = ScriptedEngine(drafts: ["memo-a": draft])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    // The audio has speech detected (or is kept whole) around 1 s, and nothing near 90 s.
    let input = try #require(await engine.inputs.first)
    #expect(input.marks == [MarkContext(index: 0, milliseconds: 1000, segmentIDs: [0])])
    // The Note extracted from the reference transcript has no Segments of the audio to cite.
    #expect(try #require(await engine.referenceInputs.first).marks.isEmpty)
    let scored = try #require(report.runs[0].results.first?.scored)
    #expect(scored.markContexts == input.marks)
    let marks = try #require(scored.score.marks)
    #expect(marks.counts.flaggedOnce == 1 && marks.counts.marks == 1)
    #expect(marks.counts.quietMarks == 1 && marks.counts.quietUnflagged == 1)
    #expect(marks.counts.onTheMoment == 1)
    #expect(report.spread(of: .marksFlaggedOnce)?.mean == 1)
    #expect(report.spread(of: .quietMarksUnflagged)?.mean == 1)
    #expect(report.spread(of: .flagsInWindow)?.mean == 1)
    #expect(report.spread(of: .flagsOnTheMoment)?.mean == 1)
  }

  @Test func fromTheReferenceTranscriptTheEngineExtractsOnceAndHearsNoAudio() async throws {
    var gold = EvalFixture.gold(
      commitment: "Send Lan the deck.", mustMention: ["lan", "deck"],
      transcript: "Lan, I will send you the deck.")
    gold.marks = [
      GoldMark(milliseconds: 1000, flag: GoldFlag(text: "Deck.", mustMention: ["deck"]))
    ]
    let fixtures = try EvalFixture.folder(["memo-a": gold])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let report = try await Evaluation(
      fixtures: fixtures, configuration: .current, transcription: .reference
    ).run(engine)

    #expect(await engine.inputs.isEmpty)
    #expect(
      await engine.referenceTranscripts.map { $0.map(\.text) } == [
        ["Lan, I will send you the deck."]
      ])
    let scored = try #require(report.runs[0].results.first?.scored)
    #expect(scored.draft.segments.map(\.text) == ["Lan, I will send you the deck."])
    #expect(scored.draft == scored.referenceDraft)
    #expect(scored.usage.audioSeconds == 0)
    #expect(scored.score.marks == nil)
    #expect(report.runs[0].total.endToEnd.counts(of: .commitment).recall == 1)
    // One extraction per fixture: 1M input tokens x $0.75, no audio.
    #expect(report.totalCost == Decimal(string: "0.75"))
  }

  @Test func aFixtureWithoutMarksHasNoMarkScoreOrMarkMetrics() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"])
    ])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")
    ])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    #expect(try #require(report.runs[0].results.first?.scored).score.marks == nil)
    #expect(try #require(await engine.inputs.first).marks.isEmpty)
    for metric in [
      Metric.marksFlaggedOnce, .quietMarksUnflagged, .flagsInWindow, .flagsOnTheMoment,
    ] {
      #expect(report.spread(of: metric) == nil)
    }
  }

  @Test func aFilterAndASampleChooseWhichFixturesRun() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"]),
      "memo-b": EvalFixture.gold(commitment: "Call the dentist.", mustMention: ["dentist"]),
      "meeting-a": EvalFixture.gold(
        commitment: "Book the room.", mustMention: ["room"], mode: .meeting, language: .vietnamese),
    ])
    func names(_ filter: FixtureFilter, sample: Int? = nil) throws -> [String] {
      try Evaluation(
        fixtures: fixtures, configuration: .current, filter: filter, sample: sample
      ).fixtureNames()
    }

    #expect(try names(.all) == ["meeting-a", "memo-a", "memo-b"])
    #expect(try names(FixtureFilter("kind=memo")) == ["memo-a", "memo-b"])
    #expect(try names(.all, sample: 2) == ["meeting-a", "memo-a"])
    #expect(throws: NoFixturesMatch.self) { try names(FixtureFilter("lang=mixed")) }
  }

  @Test func theEngineGetsTheFixturesEventTitleAndNoneWhenItHasNone() async throws {
    var meeting = EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan"])
    meeting.eventTitle = "Design sync"
    let fixtures = try EvalFixture.folder([
      "meeting-a": meeting,
      "memo-b": EvalFixture.gold(commitment: "Call the dentist.", mustMention: ["dentist"]),
    ])
    let engine = ScriptedEngine(drafts: [
      "meeting-a": EvalFixture.draft(commitment: "Send Lan the deck."),
      "memo-b": EvalFixture.draft(commitment: "Call the dentist."),
    ])

    _ = try await Evaluation(fixtures: fixtures, configuration: .current, keywords: false).run(
      engine)

    let titles = await engine.inputs.map(\.eventTitle)
    #expect(titles == ["Design sync", ""])
  }

  @Test func withoutKeywordsTheEngineGetsNoVocabulary() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan"])
    ])
    let engine = ScriptedEngine(drafts: ["memo-a": EvalFixture.draft(commitment: "Send Lan it.")])

    _ = try await Evaluation(fixtures: fixtures, configuration: .current, keywords: false).run(
      engine)

    #expect(await engine.inputs.first?.vocabulary == [])
  }

  @Test func aFailedFixtureIsReportedWithItsErrorAndTheRunContinues() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan"]),
      "memo-b": EvalFixture.gold(commitment: "Call the dentist.", mustMention: ["dentist"]),
    ])
    let engine = ScriptedEngine(drafts: [
      "memo-b": EvalFixture.draft(commitment: "Call the dentist.")
    ])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    let run = report.runs[0]
    #expect(run.results.map(\.name) == ["memo-a", "memo-b"])
    #expect(run.results.first?.outcome == .failed("rateLimited"))
    #expect(
      run.total.endToEnd.counts(of: .commitment)
        == KindCounts(truePositives: 1, falsePositives: 0, falseNegatives: 0))
  }

  @Test func withAJudgeItsVerdictsMatchItemsAndItChecksTheGoldQuestions() async throws {
    var gold = EvalFixture.gold(
      commitment: "Send Lan the deck.", mustMention: ["lan", "deck", "friday"],
      transcript: "I will send Lan the deck.")
    gold.questions = [
      GoldQuestion(question: "What do I send Lan?", answer: "The deck."),
      GoldQuestion(question: "When is the launch?", answer: "January."),
    ]
    let fixtures = try EvalFixture.folder(["memo-a": gold])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])
    let judge = KnownJudge()

    let report = try await Evaluation(fixtures: fixtures, configuration: .current)
      .run(engine, judge: judge)

    let score = try #require(report.runs[0].results.first?.scored?.score)
    // The keyword rule wants "friday"; the judge accepts the paraphrase.
    #expect(score.endToEnd.counts(of: .commitment).recall == 1)
    #expect(score.onReference.counts(of: .commitment).recall == 1)
    #expect(score.faithfulness == FaithfulnessCounts(questions: 2, answered: 1))
    #expect(report.spread(of: .questionsAnswered)?.mean == 0.5)
    #expect(await judge.questions.count == 2)
  }

  @Test func withoutAJudgeTheKeywordRuleMatchesAndNoQuestionIsChecked() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(
        commitment: "Send Lan the deck.", mustMention: ["lan", "deck", "friday"])
    ])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send the deck to Lan.")
    ])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    let score = try #require(report.runs[0].results.first?.scored?.score)
    #expect(score.endToEnd.counts(of: .commitment).recall == 0)
    #expect(score.faithfulness == nil)
    #expect(report.spread(of: .questionsAnswered) == nil)
  }

  @Test func eachFixtureIsScoredByStage() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(
        commitment: "Send Lan the deck.", mustMention: ["lan", "deck"],
        transcript: "I will send Lan the deck.")
    ])
    let engine = ScriptedEngine(
      drafts: [
        "memo-a": EvalFixture.draft(
          commitment: "Send the desk to Lan.", transcript: "I will send Lan the desk.")
      ],
      referenceDrafts: ["memo-a": EvalFixture.draft(commitment: "Send Lan the deck.")])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    let scored = try #require(report.runs[0].results.first?.scored)
    // Transcription: one word of six wrong.
    #expect(scored.score.transcription.wordErrorRate == 1.0 / 6)
    // End to end the desk misses; from the reference transcript the deck is found.
    #expect(scored.score.endToEnd.counts(of: .commitment).recall == 0)
    #expect(scored.score.onReference.counts(of: .commitment).recall == 1)
    #expect(scored.score.recordingSeconds > 1.5)
    // The reference transcript went to the Engine as Segments.
    let transcripts = await engine.referenceTranscripts
    #expect(transcripts.first?.map(\.text) == ["I will send Lan the deck."])
    #expect(report.spread(of: .referenceItemF1)?.mean == 1)
    #expect(report.spread(of: .itemF1)?.mean == 0)
    let hours = scored.score.recordingSeconds / 3600
    #expect(report.spread(of: .criticalErrorsPerHour)?.mean == 2 / hours)
  }
}

extension EvaluationTests {
  @Test func meetingsAreScoredOnTheirOwnAsWellAsInTheTotal() async throws {
    let fixtures = try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"]),
      "meeting-a": EvalFixture.gold(
        commitment: "Book the room.", mustMention: ["room"], mode: .meeting),
      "meeting-b": EvalFixture.gold(
        commitment: "Email Minh.", mustMention: ["minh"], mode: .auto),
    ])
    let engine = ScriptedEngine(drafts: [
      "memo-a": EvalFixture.draft(commitment: "Send the deck."),
      "meeting-a": EvalFixture.draft(commitment: "Book the room."),
      "meeting-b": EvalFixture.draft(commitment: "Order pizza."),
    ])

    let report = try await Evaluation(fixtures: fixtures, configuration: .current).run(engine)

    // Grouped by the fixture's name: memo-*, meeting-*, lecture-*.
    let run = report.runs[0]
    let meetings = run.total(group: "meeting").endToEnd.counts(of: .commitment)
    #expect(meetings == KindCounts(truePositives: 1, falsePositives: 1, falseNegatives: 1))
    #expect(meetings.recall == 0.5)
    #expect(run.total(group: "memo").endToEnd.counts(of: .commitment).recall == 1)
    #expect(report.groups == ["meeting", "memo"])
  }
}

/// An Engine that returns the next scripted draft each time it is asked, so
/// repeat runs of one fixture can differ. From the reference transcript it
/// returns the draft it last made.
actor SequenceEngine: Engine {
  private var drafts: [NoteDraft]
  private var last: NoteDraft?

  init(drafts: [NoteDraft]) {
    self.drafts = drafts
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    guard !drafts.isEmpty else { throw EngineError.rateLimited }
    let draft = drafts.removeFirst()
    last = draft
    return EngineResult(draft: draft, usage: ScriptedEngine.usage)
  }

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    guard let last else { throw EngineError.rateLimited }
    return EngineResult(draft: last.withSegments(transcript), usage: ScriptedEngine.referenceUsage)
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    throw EngineError.refused
  }
}

@Suite struct RepeatRunTests {
  private func fixtures() throws -> URL {
    try EvalFixture.folder([
      "memo-a": EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["deck"]),
      "meeting-a": EvalFixture.gold(
        commitment: "Book the room.", mustMention: ["room"], mode: .meeting),
    ])
  }

  @Test func everyFixtureRunsOncePerRunAndEachRunIsScoredOnItsOwn() async throws {
    // Fixtures run in name order, so the draft order is meeting, memo per run.
    let engine = SequenceEngine(drafts: [
      EvalFixture.draft(commitment: "Book the room."),
      EvalFixture.draft(commitment: "Send the deck."),
      EvalFixture.draft(commitment: "Order pizza."),
      EvalFixture.draft(commitment: "Send the deck."),
      EvalFixture.draft(commitment: "Book the room."), EvalFixture.draft(commitment: "Buy milk."),
    ])

    let report = try await Evaluation(fixtures: try fixtures(), configuration: .current, runs: 3)
      .run(engine)

    #expect(report.runs.count == 3)
    #expect(
      report.runs.map { $0.results.map(\.name) }
        == Array(repeating: ["meeting-a", "memo-a"], count: 3))
    #expect(report.spread(of: .commitmentRecall)?.perRun == [1, 0.5, 0.5])
  }

  @Test func theReportGivesTheMeanAndTheWorstRunOfEveryNumber() async throws {
    let engine = SequenceEngine(drafts: [
      EvalFixture.draft(commitment: "Book the room."),
      EvalFixture.draft(commitment: "Send the deck."),
      EvalFixture.draft(commitment: "Order pizza."), EvalFixture.draft(commitment: "Buy milk."),
    ])

    let report = try await Evaluation(fixtures: try fixtures(), configuration: .current, runs: 2)
      .run(engine)

    let recall = try #require(report.spread(of: .commitmentRecall))
    #expect(recall.perRun == [1, 0])
    #expect(recall.mean == 0.5)
    #expect(recall.worst == 0)
    let critical = try #require(report.spread(of: .criticalErrorsPerHour))
    #expect(critical.perRun[0] == 0)
    #expect(critical.worst == critical.perRun[1])
    #expect(critical.perRun[1] > 0)
    // No Vietnamese in the set: no syllable error rate.
    #expect(report.spread(of: .syllableErrorRate) == nil)
    // 2 runs x 2 fixtures x ($0.7545 to make the Note + $0.75 from the reference).
    #expect(report.totalCost == Decimal(string: "6.018"))
    #expect(report.meanCostPerFixture == Decimal(string: "0.7545"))
    #expect(report.costPerRecordingHour != nil)
    #expect(report.meanSecondsPerFixture >= 0)
  }

  @Test func eachGroupHasItsOwnMeanAndWorstRun() async throws {
    let engine = SequenceEngine(drafts: [
      EvalFixture.draft(commitment: "Book the room."), EvalFixture.draft(commitment: "Buy milk."),
      EvalFixture.draft(commitment: "Order pizza."),
      EvalFixture.draft(commitment: "Send the deck."),
    ])

    let report = try await Evaluation(fixtures: try fixtures(), configuration: .current, runs: 2)
      .run(engine)

    #expect(report.groups == ["meeting", "memo"])
    #expect(report.spread(of: .commitmentRecall, group: "meeting")?.perRun == [1, 0])
    #expect(report.spread(of: .commitmentRecall, group: "memo")?.perRun == [0, 1])
    #expect(report.spread(of: .commitmentRecall, group: "memo")?.worst == 0)
  }

  @Test func aFailedFixtureInOneRunDoesNotStopTheOthers() async throws {
    let engine = SequenceEngine(drafts: [EvalFixture.draft(commitment: "Book the room.")])

    let report = try await Evaluation(fixtures: try fixtures(), configuration: .current, runs: 2)
      .run(engine)

    #expect(report.runs.count == 2)
    #expect(report.failures == 3)
    #expect(report.runs[0].results.map(\.outcome).contains(.failed("rateLimited")))
  }
}

@Suite struct SecretsTests {
  @Test func theKeyIsReadFromTheEnvFile() throws {
    let file = TestScratch.path("env")
    try "# comment\nOTHER=1\nexport OPENAI_API_KEY=\"sk-from-file\"\n".write(
      to: file, atomically: true, encoding: .utf8)
    #expect(try Secrets.value(named: "OPENAI_API_KEY", envFile: file) == "sk-from-file")
  }

  @Test func aMissingKeyIsAnErrorThatNamesTheFileButNoValue() throws {
    let file = TestScratch.path("env")
    try "OTHER=secret-value\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(throws: Secrets.Missing.self) {
      try Secrets.value(named: "OPENAI_API_KEY", envFile: file)
    }
  }
}
