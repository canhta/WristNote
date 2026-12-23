import Foundation
import FoundationModels
import NoteKit
import Synchronization
import Testing
import WristKitTestSupport

@testable import EngineKit

/// What every Engine must do, whichever services stand behind it (ADR-0004).
/// Each test runs once per Engine; a harness turns the same script into the
/// replies that Engine's own services give.
@Suite struct EngineContractTests {
  static let harnesses: [any EngineHarness] = [OpenAIHarness(), AppleHarness()]

  private static let speech = [
    "Send Lan the revised deck by Friday. Minh wants the budget too.",
    "Huy will book the room for Tuesday.",
  ]

  private static let segments = [
    Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 8_000, text: speech[0]),
    Segment(id: 1, startMilliseconds: 8_000, durationMilliseconds: 6_000, text: speech[1]),
  ]

  /// Two Items: the Wearer's commitment, and Huy's promise, which the model
  /// calls a commitment and every Engine must file as a follow-up.
  private static var note: [String: Any] {
    [
      "chosenLanguage": "en",
      "title": "Deck for Lan",
      "oneLiner": "Send Lan the revised deck by Friday.",
      "mode": "memo",
      "flags": [],
      "items": [
        [
          "kind": "commitment",
          "text": "Send Lan the revised deck by Friday.",
          "wristText": "Send Lan the revised deck",
          "toDoTitle": "",
          "toDoDetails": "",
          "urgent": false,
          "owner": ["kind": "me", "name": NSNull()],
          "due": OpenAIReply.spokenDate("weekday", weekday: "friday", weeksAhead: 0),
          "confidence": 0.9,
          "segmentIDs": [0],
          "quote": "Send Lan the revised deck",
        ],
        [
          "kind": "commitment",
          "text": "Huy will book the room for Tuesday.",
          "wristText": "Huy books the room",
          "toDoTitle": "",
          "toDoDetails": "",
          "urgent": false,
          "owner": ["kind": "named", "name": "Huy"],
          "due": OpenAIReply.spokenDate("weekday", weekday: "tuesday", weeksAhead: 0),
          "confidence": 0.8,
          "segmentIDs": [1],
          "quote": "Huy will book the room",
        ],
      ],
    ]
  }

  private static func input() throws -> EngineInput {
    let audio = try [EngineFixture.audioFile(), EngineFixture.audioFile()]
    return EngineFixture.input(
      segments: [
        SegmentAudio(id: 0, audio: audio[0], startMilliseconds: 0, durationMilliseconds: 8_000),
        SegmentAudio(id: 1, audio: audio[1], startMilliseconds: 8_000, durationMilliseconds: 6_000),
      ])
  }

  private static func question(_ text: String = "Who books the room?") -> QuestionInput {
    QuestionInput(
      noteID: UUID(), question: text, segments: segments,
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt)
  }

  @Test(arguments: harnesses)
  func makesTheNoteFromWhatEachSegmentSaidOnTheEnginesTimeline(harness: any EngineHarness)
    async throws
  {
    let input = try Self.input()
    let engine = try await harness.engine(
      input: input, speech: Self.speech, replies: [.note(Self.note)])

    let draft = try await engine.makeNote(from: input).draft

    #expect(draft.segments == Self.segments)
    #expect(draft.title == "Deck for Lan")
    #expect(draft.mode == .memo)
    #expect(draft.items.map(\.kind) == [.commitment, .followUp])
    #expect(draft.items.map(\.owner) == [.me, .named("Huy")])
    #expect(draft.items.map(\.due) == [.weekday(6, weeksAhead: 0), .weekday(3, weeksAhead: 0)])
    #expect(draft.items.map(\.evidence.segmentIDs) == [[0], [1]])
    #expect(draft.items.map(\.evidence.timestampMilliseconds) == [0, 8_000])
  }

  @Test(arguments: harnesses)
  func writesTheNoteAgainFromATranscriptInHandWithoutHearingAnyAudio(
    harness: any EngineHarness
  ) async throws {
    let engine = try await harness.engine(
      input: try Self.input(), speech: [], replies: [.note(Self.note)])

    let result = try await engine.extractNote(from: Self.segments, input: try Self.input())

    #expect(result.draft.segments == Self.segments)
    #expect(result.draft.items.count == 2)
    #expect(result.usage.audioSeconds == 0)
    #expect(await harness.heardAudio() == 0)
  }

  @Test(arguments: harnesses)
  func answersAQuestionWithTheSegmentsItComesFrom(harness: any EngineHarness) async throws {
    let engine = try await harness.engine(
      input: try Self.input(), speech: [],
      replies: [
        .answer(["inTranscript": true, "answer": "Huy books the room.", "segmentIDs": [1]])
      ])

    let answer = try await engine.answer(Self.question()).draft

    #expect(
      answer == AnswerDraft(text: "Huy books the room.", isInTranscript: true, segmentIDs: [1]))
  }

  @Test(arguments: harnesses)
  func saysSoWhenTheTranscriptDoesNotHoldTheAnswer(harness: any EngineHarness) async throws {
    let engine = try await harness.engine(
      input: try Self.input(), speech: [],
      replies: [
        .answer([
          "inTranscript": false, "answer": "The recording doesn't say.", "segmentIDs": [Int](),
        ])
      ])

    let answer = try await engine.answer(Self.question("What is the budget?")).draft

    #expect(!answer.isInTranscript)
    #expect(answer.segmentIDs.isEmpty)
  }

  @Test(arguments: harnesses)
  func aModelThatDeclinesIsARefusal(harness: any EngineHarness) async throws {
    let engine = try await harness.engine(
      input: try Self.input(), speech: [], replies: [.refusal, .refusal])

    await #expect(throws: EngineError.refused) {
      try await engine.extractNote(from: Self.segments, input: try Self.input())
    }
    await #expect(throws: EngineError.refused) {
      try await engine.answer(Self.question())
    }
  }

  @Test(arguments: harnesses)
  func aBusyModelIsARetryableRateLimit(harness: any EngineHarness) async throws {
    let engine = try await harness.engine(
      input: try Self.input(), speech: [], replies: [.rateLimited])

    let error = await #expect(throws: EngineError.self) {
      try await engine.extractNote(from: Self.segments, input: try Self.input())
    }
    #expect(error == .rateLimited)
    #expect(error?.isRetryable == true)
  }

  @Test(arguments: harnesses)
  func extractionWritesNoSections(harness: any EngineHarness) async throws {
    let engine = try await harness.engine(
      input: try Self.input(), speech: [], replies: [.note(Self.note)])

    let draft = try await engine.extractNote(from: Self.segments, input: try Self.input()).draft

    // Sections come only from the summary pass (ADR-0012).
    #expect(draft.sections.isEmpty)
  }
}

/// A reply an Engine's model gives in a contract test.
enum ContractReply {
  case note([String: Any])
  case answer([String: Any])
  case refusal
  case rateLimited
}

/// Builds one Engine on scripted services.
protocol EngineHarness: Sendable, CustomTestStringConvertible {
  /// An Engine that hears `speech[i]` in the audio of `input.segments[i]`
  /// and whose model gives `replies` in order.
  func engine(input: EngineInput, speech: [String], replies: [ContractReply]) async throws
    -> StagedEngine
  /// How many Segments the last Engine transcribed.
  func heardAudio() async -> Int
}

final class OpenAIHarness: EngineHarness {
  private let transport = Mutex<ContractTransport?>(nil)
  var testDescription: String { "OpenAI Engine" }

  func engine(input: EngineInput, speech: [String], replies: [ContractReply]) async throws
    -> StagedEngine
  {
    let stub = ContractTransport(
      speech: Dictionary(uniqueKeysWithValues: zip(input.segments.map(\.id), speech)),
      replies: replies.map { reply in
        switch reply {
        case .note(let note): OpenAIReply.extraction(note)
        case .answer(let answer): OpenAIReply.extraction(answer, model: "gpt-5.4-mini")
        case .refusal: OpenAIReply.refusal()
        case .rateLimited: OpenAIReply.error(status: 429, code: "rate_limit_exceeded")
        }
      })
    transport.withLock { $0 = stub }
    return StagedEngine(
      OpenAIEngine(
        apiKey: "sk-test-not-a-real-key", transport: stub,
        retryPolicy: RetryPolicy(maxRetries: 0, baseDelay: .zero, jitter: { 1 }, sleep: { _ in })))
  }

  func heardAudio() async -> Int {
    guard let stub = transport.withLock({ $0 }) else { return 0 }
    return await stub.transcriptions
  }
}

/// OpenAI's HTTP layer for the contract: a transcription request is answered
/// with the speech of the Segment it uploads, whatever order the Engine sends
/// them in; every other request gets the next scripted reply.
actor ContractTransport: HTTPTransport {
  private let speech: [Int: String]
  private var replies: [StubTransport.Reply]
  private(set) var transcriptions = 0

  init(speech: [Int: String], replies: [StubTransport.Reply]) {
    self.speech = speech
    self.replies = replies
  }

  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
    let reply: StubTransport.Reply
    if request.url?.path().hasSuffix("audio/transcriptions") == true {
      transcriptions += 1
      let id = speech.keys.first { request.bodyText.contains("filename=\"segment-\($0).m4a\"") }
      reply = OpenAIReply.transcription(id.flatMap { speech[$0] } ?? "")
    } else {
      guard !replies.isEmpty else { throw URLError(.resourceUnavailable) }
      reply = replies.removeFirst()
    }
    guard case .response(let status, let body) = reply,
      let response = HTTPURLResponse(
        url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"])
    else { throw URLError(.networkConnectionLost) }
    return (Data(body.utf8), response)
  }
}

final class AppleHarness: EngineHarness {
  private let transcriber = Mutex<ScriptedTranscriber?>(nil)
  var testDescription: String { "Apple Engine" }

  func engine(input: EngineInput, speech: [String], replies: [ContractReply]) async throws
    -> StagedEngine
  {
    let scripted = ScriptedTranscriber(
      speech: Dictionary(uniqueKeysWithValues: zip(input.segments.map(\.audio), speech)))
    transcriber.withLock { $0 = scripted }
    let apple = appleEngine(scripted, replies: replies)
    return StagedEngine(
      transcription: [apple], writing: [apple], sections: .failure(.writingIsApple))
  }

  private func appleEngine(_ scripted: ScriptedTranscriber, replies: [ContractReply])
    -> AppleEngine
  {
    AppleEngine(
      transcriber: scripted,
      model: ScriptedLanguageModel(
        replies.map { reply in
          switch reply {
          case .note(let note): ScriptedLanguageModel.content(note)
          case .answer(let answer): ScriptedLanguageModel.content(answer)
          case .refusal:
            .failure(
              LanguageModelError.refusal(.init(explanation: "No.", debugDescription: "refused")))
          case .rateLimited:
            .failure(
              LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "busy")))
          }
        }),
      spokenLanguage: .english)
  }

  func heardAudio() async -> Int {
    guard let scripted = transcriber.withLock({ $0 }) else { return 0 }
    return await scripted.calls.count
  }
}
