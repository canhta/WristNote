import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// An Engine that returns one scripted draft per fixture, known by the folder
/// its Segment audio is in, and remembers what it was given.
actor ScriptedEngine: Engine {
  private let drafts: [String: NoteDraft]
  private(set) var inputs: [EngineInput] = []

  init(drafts: [String: NoteDraft]) {
    self.drafts = drafts
  }

  struct NoDraft: Error {}

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    inputs.append(input)
    let fixture = input.segments.first?.audio.deletingLastPathComponent().lastPathComponent
    guard let fixture, let draft = drafts[fixture] else { throw EngineError.rateLimited }
    return EngineResult(
      draft: draft,
      usage: Usage(
        audioSeconds: 60,
        tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 1_000_000, cachedInput: 0, output: 0)])
    )
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    throw EngineError.refused
  }
}

enum EvalFixture {
  /// A fixtures folder with one folder per fixture: gold.json and a short
  /// real AAC audio.m4a.
  static func folder(_ golds: [String: GoldNote]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "eval-\(UUID().uuidString)")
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

  static func gold(commitment: String, mustMention: [String], mode: Mode = .memo) -> GoldNote {
    GoldNote(
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      timeZone: "Asia/Ho_Chi_Minh",
      mode: mode,
      vocabulary: ["Lan"],
      items: [GoldItem(kind: .commitment, text: commitment, mustMention: mustMention)]
    )
  }

  static func draft(commitment: String) -> NoteDraft {
    NoteDraft(
      title: "t", oneLiner: "o", mode: .memo,
      items: [
        DraftItem(
          kind: .commitment, text: commitment, wristText: commitment, owner: .me, due: nil,
          confidence: 0.9, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
      ],
      segments: [])
  }
}

@Suite struct EvaluationTests {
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

    #expect(report.results.map(\.name) == ["memo-a", "memo-b"])
    #expect(report.total.commitmentRecall == 0.5)
    #expect(report.total.hallucinationRate == 0.5)
    // Per fixture: 1 audio minute x $0.0045 + 1M input tokens x $0.75.
    #expect(report.totalCost == Decimal(string: "1.509"))

    let inputs = await engine.inputs
    let input = try #require(inputs.first)
    #expect(input.mode == .memo)
    #expect(input.vocabulary == ["Lan"])
    #expect(input.timeZone.identifier == "Asia/Ho_Chi_Minh")
    #expect(input.recordedAt == Date(timeIntervalSince1970: 1_797_213_600))
    #expect((1900...2300).contains(input.durationMilliseconds))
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

    #expect(report.results.map(\.name) == ["memo-a", "memo-b"])
    #expect(report.results.first?.outcome == .failed("rateLimited"))
    #expect(report.total.goldCommitments == 1)
    #expect(report.total.commitmentRecall == 1)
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
    let meetings = report.total(group: "meeting")
    #expect(meetings.goldCommitments == 2)
    #expect(meetings.commitmentRecall == 0.5)
    #expect(meetings.hallucinationRate == 0.5)
    #expect(report.total(group: "memo").commitmentRecall == 1)
    #expect(report.groups == ["meeting", "memo"])
  }
}

@Suite struct SecretsTests {
  @Test func theKeyIsReadFromTheEnvFile() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "env-\(UUID().uuidString)")
    try "# comment\nOTHER=1\nexport OPENAI_API_KEY=\"sk-from-file\"\n".write(
      to: file, atomically: true, encoding: .utf8)
    #expect(try Secrets.openAIKey(envFile: file) == "sk-from-file")
  }

  @Test func aMissingKeyIsAnErrorThatNamesTheFileButNoValue() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "env-\(UUID().uuidString)")
    try "OTHER=secret-value\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(throws: Secrets.Missing.self) { try Secrets.openAIKey(envFile: file) }
  }
}
