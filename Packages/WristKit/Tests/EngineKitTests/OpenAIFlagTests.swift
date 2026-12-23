import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

/// Flagged Marks through the OpenAI Engine: what the model is told about each
/// Mark, and how its summaries come back.
@Suite struct OpenAIFlagTests {
  static let marks = [
    MarkContext(index: 0, milliseconds: 10_000, segmentIDs: [0]),
    MarkContext(index: 2, milliseconds: 105_000, segmentIDs: [1, 2]),
  ]

  private func extraction(
    marks: [MarkContext], flags: [[String: Any]] = []
  ) async throws -> (request: URLRequest, draft: NoteDraft) {
    var note = OpenAIReply.memoNote
    note["flags"] = flags
    let transport = StubTransport(
      Array(repeating: OpenAIReply.transcription("Send Lan the revised deck by Friday."), count: 3)
        + [OpenAIReply.extraction(note)])
    let engine = OpenAIEngine(apiKey: "sk-test-not-a-real-key", transport: transport)
    let audio = try EngineFixture.audioFile()
    let result = try await engine.makeNote(
      from: EngineFixture.input(
        segments: (0..<3).map {
          SegmentAudio(
            id: $0, audio: audio, startMilliseconds: $0 * 21_000, durationMilliseconds: 21_000)
        }, marks: marks))
    return (try #require(await transport.requests.last), result.draft)
  }

  @Test func theModelIsToldEachMarkAndTheSegmentsAroundIt() async throws {
    let (request, _) = try await extraction(marks: Self.marks)

    let input = try #require(request.jsonBody["input"] as? String)
    #expect(input.contains("Mark 0 at 0:10: Segments 0"))
    #expect(input.contains("Mark 2 at 1:45: Segments 1, 2"))
    #expect(input.contains("Mark 0 at 0:10: Segments 0, at the words \"Lan the revised deck\""))
  }

  @Test func aRecordingWithoutMarksSaysNothingAboutThem() async throws {
    let (request, _) = try await extraction(marks: [])

    let input = try #require(request.jsonBody["input"] as? String)
    #expect(!input.contains("Mark"))
  }

  @Test func theSchemaAsksForOneSummaryPerMark() async throws {
    let (request, _) = try await extraction(marks: Self.marks)

    let format = try #require(
      (request.jsonBody["text"] as? [String: Any])?["format"] as? [String: Any])
    let schema = try #require(format["schema"] as? [String: Any])
    let properties = try #require(schema["properties"] as? [String: Any])
    let flags = try #require(properties["flags"] as? [String: Any])
    let flag = try #require(flags["items"] as? [String: Any])
    #expect(flag["required"] as? [String] == ["mark", "summary"])
    #expect(flag["additionalProperties"] as? Bool == false)
  }

  @Test func theSummariesComeBackAsFlagsOnTheDraft() async throws {
    let (_, draft) = try await extraction(
      marks: Self.marks,
      flags: [
        ["mark": 0, "summary": "Pricing was the open question."],
        ["mark": 2, "summary": "Lan owns the vendor call."],
      ])

    #expect(
      draft.flags == [
        DraftFlag(markIndex: 0, summary: "Pricing was the open question."),
        DraftFlag(markIndex: 2, summary: "Lan owns the vendor call."),
      ])
  }
}

/// A Mark with nothing said around it after transcription gets no flag.
@Suite struct MarkSpeechTests {
  static let transcript = [
    Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 10_000, text: "  \n"),
    Segment(id: 1, startMilliseconds: 10_000, durationMilliseconds: 10_000, text: "Pricing."),
  ]

  @Test func aMarkKeepsOnlyTheSegmentsThatHoldSpeech() {
    let mark = MarkContext(index: 0, milliseconds: 10_000, segmentIDs: [0, 1, 7])

    #expect(
      mark.speaking(in: Self.transcript)
        == MarkContext(index: 0, milliseconds: 10_000, segmentIDs: [1]))
  }

  @Test func aMarkWhoseSegmentsAreBlankOrMissingIsNotGiven() {
    #expect(
      MarkContext(index: 0, milliseconds: 5_000, segmentIDs: [0]).speaking(in: Self.transcript)
        == nil)
    #expect(
      MarkContext(index: 0, milliseconds: 5_000, segmentIDs: [7]).speaking(in: Self.transcript)
        == nil)
  }

  /// #82: a Mark 12 s into a long Segment, and one just after it ended.
  @Test func aMarkComesWithTheWordsSaidThen() {
    let words = (0..<60).map { "w\($0)" }.joined(separator: " ")
    let transcript = [
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 60_000, text: words),
      Segment(id: 1, startMilliseconds: 70_000, durationMilliseconds: 10_000, text: "Later on."),
    ]
    func said(at milliseconds: Int) -> String {
      MarkContext(index: 0, milliseconds: milliseconds, segmentIDs: [0, 1]).words(in: transcript)
    }

    #expect(said(at: 12_000) == (6..<15).map { "w\($0)" }.joined(separator: " "))
    #expect(said(at: 2_000) == "w0 w1 w2 w3 w4")
    #expect(said(at: 63_000) == "w57 w58 w59")
  }

  @Test func theModelIsNotAskedForAMarkWithNoSpeechAfterTranscription() async throws {
    let transport = StubTransport([OpenAIReply.extraction(OpenAIReply.memoNote)])
    let engine = OpenAIEngine(apiKey: "sk-test-not-a-real-key", transport: transport)
    _ = try await engine.extractNote(
      from: Self.transcript,
      input: EngineFixture.input(
        segments: [], marks: [MarkContext(index: 0, milliseconds: 5_000, segmentIDs: [0])]))

    let request = try #require(await transport.requests.last)
    let input = try #require(request.jsonBody["input"] as? String)
    #expect(!input.contains("Mark"))
  }
}
