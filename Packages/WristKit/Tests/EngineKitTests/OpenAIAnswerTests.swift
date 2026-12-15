import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

@Suite struct OpenAIAnswerTests {
  private func engine(_ transport: StubTransport) -> OpenAIEngine {
    OpenAIEngine(
      apiKey: "sk-test-not-a-real-key",
      transport: transport,
      retryPolicy: RetryPolicy(
        maxRetries: 0, baseDelay: .zero, jitter: { 1 }, sleep: { _ in })
    )
  }

  private static let segments = [
    Segment(
      id: 0, startMilliseconds: 0, durationMilliseconds: 8_000,
      text: "Minh asked for the budget numbers by Thursday."),
    Segment(
      id: 1, startMilliseconds: 8_000, durationMilliseconds: 6_000,
      text: "I'll send Lan the revised deck by Friday."),
  ]

  private static func input(question: String = "What did Minh want by Thursday?") -> QuestionInput {
    QuestionInput(
      noteID: UUID(),
      question: question,
      segments: segments,
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt
    )
  }

  private static func reply(
    inTranscript: Bool = true,
    answer: String = "Minh wanted the budget numbers.",
    segmentIDs: [Int] = [0]
  ) -> StubTransport.Reply {
    OpenAIReply.extraction(
      ["inTranscript": inTranscript, "answer": answer, "segmentIDs": segmentIDs],
      inputTokens: 400, cachedTokens: 0, outputTokens: 40)
  }

  @Test func answersFromTheTranscriptWithItsEvidenceSegmentsAndUsage() async throws {
    let transport = StubTransport([Self.reply()])
    let result = try await engine(transport).answer(Self.input())

    #expect(
      result.draft
        == AnswerDraft(
          text: "Minh wanted the budget numbers.", isInTranscript: true, segmentIDs: [0]))
    #expect(
      result.usage
        == Usage(
          audioSeconds: 0,
          tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 400, cachedInput: 0, output: 40)]))
  }

  @Test func theAnswerRequestIsSentForTheNoteAskedAbout() async throws {
    let transport = StubTransport([Self.reply()])
    let input = Self.input()
    _ = try await engine(transport).answer(input)

    #expect(await transport.noteIDs == [input.noteID])
  }

  @Test func asksTheConfiguredModelForAStrictSchemaWithOnlyTheTranscriptAndTheQuestion()
    async throws
  {
    let transport = StubTransport([Self.reply()])
    _ = try await engine(transport).answer(Self.input())

    let request = try #require(await transport.requests.first)
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-not-a-real-key")
    let body = request.jsonBody
    #expect(body["model"] as? String == ModelConfiguration.current.answer.id)
    #expect(body["store"] as? Bool == false)
    let message = try #require(body["input"] as? String)
    #expect(message.contains("[0] Minh asked for the budget numbers by Thursday."))
    #expect(message.contains("[1] I'll send Lan the revised deck by Friday."))
    #expect(message.contains("What did Minh want by Thursday?"))
    #expect(message.contains("Monday, 2026-12-14"))
    let instructions = try #require(body["instructions"] as? String)
    #expect(instructions.contains("60 words"))
    #expect(instructions.contains("only"))
    let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
    #expect(format["strict"] as? Bool == true)
    let schema = try #require(format["schema"] as? [String: Any])
    #expect(schema["required"] as? [String] == ["inTranscript", "answer", "segmentIDs"])
  }

  @Test func reportsWhenTheTranscriptDoesNotHoldTheAnswer() async throws {
    let transport = StubTransport([
      Self.reply(inTranscript: false, answer: "That isn't in this Note.", segmentIDs: [])
    ])
    let result = try await engine(transport).answer(Self.input(question: "Who won the match?"))

    #expect(
      result.draft
        == AnswerDraft(text: "That isn't in this Note.", isInTranscript: false, segmentIDs: []))
  }

  @Test func failuresAreEngineErrors() async throws {
    await #expect(throws: EngineError.invalidKey) {
      try await engine(
        StubTransport([OpenAIReply.error(status: 401, code: "invalid_api_key")])
      ).answer(Self.input())
    }
    await #expect(throws: EngineError.network) {
      try await engine(StubTransport([.networkFailure])).answer(Self.input())
    }
    await #expect(throws: EngineError.refused) {
      try await engine(StubTransport([OpenAIReply.refusal()])).answer(Self.input())
    }
    await #expect(throws: EngineError.malformedResponse) {
      try await engine(
        StubTransport([OpenAIReply.extraction(["unexpected": true])])
      ).answer(Self.input())
    }
  }

  @Test func theAnswerModelIsPricedSoItsUsageHasACost() {
    let usage = Usage(
      audioSeconds: 0,
      tokensByModel: [
        ModelConfiguration.current.answer.id: TokenUsage(
          input: 1_000_000, cachedInput: 0, output: 0)
      ])
    #expect(ModelConfiguration.current.cost(of: usage) != nil)
  }
}
