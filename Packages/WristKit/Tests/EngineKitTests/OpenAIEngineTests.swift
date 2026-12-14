import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

@Suite struct OpenAIEngineTests {
  private func engine(_ transport: StubTransport, sleeper: SleepRecorder = SleepRecorder())
    -> OpenAIEngine
  {
    OpenAIEngine(
      apiKey: "sk-test-not-a-real-key",
      transport: transport,
      retryPolicy: RetryPolicy(
        maxRetries: 2,
        baseDelay: .milliseconds(500),
        jitter: { 0.5 },
        sleep: { await sleeper.sleep($0) }
      )
    )
  }

  @Test func transcribesTheRecordingWithGPTTranscribeEnglishAndVietnameseAndKeywords()
    async throws
  {
    let transport = StubTransport([
      OpenAIReply.transcription("Send Lan the revised deck by Friday."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    _ = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    let request = try #require(await transport.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/audio/transcriptions")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-not-a-real-key")
    #expect(
      request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=")
        == true)
    #expect(request.formValues("model") == ["gpt-transcribe"])
    #expect(request.formValues("languages[]") == ["en", "vi"])
    #expect(request.formValues("language").isEmpty)
    #expect(request.formValues("keywords[]") == ["Lan", "Minh"])
    #expect(request.formValues("prompt").count == 1)
    #expect(request.formValues("response_format") == ["json"])
    #expect(request.bodyText.contains("name=\"file\"; filename=\"segment-0.m4a\""))
    #expect(request.bodyText.contains("fake-aac-bytes"))
  }

  @Test func extractsTheNoteWithTheMemoModelThroughTheResponsesAPIWithAStrictSchema()
    async throws
  {
    let transport = StubTransport([
      OpenAIReply.transcription("Send Lan the revised deck by Friday."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    _ = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    let requests = await transport.requests
    #expect(requests.count == 2)
    let request = try #require(requests.last)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-not-a-real-key")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = request.jsonBody
    #expect(body["model"] as? String == "gpt-5.4-mini")
    #expect(body["store"] as? Bool == false)
    let input = try #require(body["input"] as? String)
    #expect(input.contains("[0] Send Lan the revised deck by Friday."))
    #expect(input.contains("Monday, 2026-12-14"))
    #expect(input.contains("Asia/Ho_Chi_Minh"))
    let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
    #expect(format["type"] as? String == "json_schema")
    #expect(format["strict"] as? Bool == true)
    let schema = try #require(format["schema"] as? [String: Any])
    #expect(schema["additionalProperties"] as? Bool == false)
    #expect(schema["required"] as? [String] == ["title", "oneLiner", "mode", "items"])
  }

  @Test func decodesTheStructuredNoteIntoADraftWithTheTranscriptAsItsSegment() async throws {
    let transport = StubTransport([
      OpenAIReply.transcription("Send Lan the revised deck by Friday."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    let result = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    let draft = result.draft
    #expect(draft.title == "Deck for Lan")
    #expect(draft.oneLiner == "Send Lan the revised deck by Friday; Minh wants the budget.")
    #expect(draft.mode == .memo)
    #expect(
      draft.segments == [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 21_000,
          text: "Send Lan the revised deck by Friday.")
      ])
    // 2026-12-18 00:00 in Ho Chi Minh City (+07:00).
    let friday = Date(timeIntervalSince1970: 1_797_526_800)
    #expect(
      draft.items == [
        ItemContent(
          kind: .commitment,
          text: "Send Lan the revised deck by Friday.",
          wristText: "Send Lan the revised deck",
          owner: .me,
          due: friday,
          confidence: 0.9,
          evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0)
        ),
        ItemContent(
          kind: .ask,
          text: "Minh asked for the budget numbers.",
          wristText: "Budget numbers for Minh",
          owner: .named("Minh"),
          due: nil,
          confidence: 0.7,
          evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0)
        ),
      ])
  }

  @Test func reportsAudioSecondsAndTokensPerModelAsUsage() async throws {
    let transport = StubTransport([
      OpenAIReply.transcription("Hello.", seconds: 21),
      OpenAIReply.extraction(
        OpenAIReply.memoNote, inputTokens: 900, cachedTokens: 100, outputTokens: 300),
    ])
    let result = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    #expect(
      result.usage
        == Usage(
          audioSeconds: 21,
          tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 900, cachedInput: 100, output: 300)]
        ))
  }

  @Test func anItemWithUnclearOwnershipKeepsAtMostHalfConfidenceAndAnUnreadableDueIsDropped()
    async throws
  {
    var note = OpenAIReply.memoNote
    note["items"] = [
      [
        "kind": "task",
        "text": "Book the room.",
        "wristText": "Book the room",
        "owner": ["kind": "named", "name": " "],
        "due": "next week",
        "confidence": 0.95,
        "segmentIDs": [0],
      ]
    ]
    let transport = StubTransport([
      OpenAIReply.transcription("Someone should book the room next week."),
      OpenAIReply.extraction(note),
    ])
    let result = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    let item = try #require(result.draft.items.first)
    #expect(item.owner == .unknown)
    #expect(item.confidence == 0.5)
    #expect(item.due == nil)
  }

  @Test func keywordsAreOneLineWithoutAngleBracketsDeduplicatedAndAtMostFifty() async throws {
    let vocabulary =
      ["Lan\nNguyen", "<Minh>", "lan\nnguyen", "  ", "WristNote"]
      + (1...60).map { "term\($0)" }
    let transport = StubTransport([
      OpenAIReply.transcription("Hello."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    _ = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile(), vocabulary: vocabulary))

    let keywords = try #require(await transport.requests.first).formValues("keywords[]")
    #expect(keywords.count == 50)
    #expect(Array(keywords.prefix(4)) == ["Lan Nguyen", "Minh", "WristNote", "term1"])
    #expect(keywords.last == "term47")
  }

  // MARK: Retries

  @Test func aServerErrorIsRetriedTwiceWithJitteredBackoffThenSucceeds() async throws {
    let sleeper = SleepRecorder()
    let transport = StubTransport([
      OpenAIReply.error(status: 503, code: nil),
      .networkFailure,
      OpenAIReply.transcription("Hello."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    let result = try await engine(transport, sleeper: sleeper).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    #expect(result.draft.title == "Deck for Lan")
    #expect(await transport.requests.count == 4)
    // Jitter 0.5 scales by 1.0: base 500 ms, then doubled.
    #expect(await sleeper.delays == [.milliseconds(500), .milliseconds(1000)])
  }

  @Test func jitterSpreadsTheDelayBetweenHalfAndOneAndAHalfTimesTheBackoff() {
    let low = RetryPolicy(maxRetries: 2, baseDelay: .seconds(1), jitter: { 0 }, sleep: { _ in })
    let high = RetryPolicy(
      maxRetries: 2, baseDelay: .seconds(1), jitter: { 0.999 }, sleep: { _ in })
    #expect(low.delay(beforeRetry: 1) == .milliseconds(500))
    #expect(low.delay(beforeRetry: 2) == .seconds(1))
    #expect(high.delay(beforeRetry: 2) > .milliseconds(2990))
    #expect(high.delay(beforeRetry: 2) < .seconds(3))
  }

  @Test func aRateLimitThatOutlastsTwoRetriesFailsAsRateLimited() async throws {
    let sleeper = SleepRecorder()
    let transport = StubTransport([
      OpenAIReply.error(status: 429, code: "rate_limit_exceeded"),
      OpenAIReply.error(status: 429, code: "rate_limit_exceeded"),
      OpenAIReply.error(status: 429, code: "rate_limit_exceeded"),
      OpenAIReply.transcription("never reached"),
    ])
    await #expect(throws: EngineError.rateLimited) {
      try await engine(transport, sleeper: sleeper).makeNote(
        from: EngineFixture.input(audio: try EngineFixture.audioFile()))
    }
    #expect(await transport.requests.count == 3)
    #expect(await sleeper.delays.count == 2)
  }

  @Test func extractionIsRetriedOnItsOwnWithoutTranscribingAgain() async throws {
    let transport = StubTransport([
      OpenAIReply.transcription("Hello."),
      OpenAIReply.error(status: 500, code: nil),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    _ = try await engine(transport).makeNote(
      from: EngineFixture.input(audio: try EngineFixture.audioFile()))

    let paths = await transport.requests.compactMap { $0.url?.path() }
    #expect(paths == ["/v1/audio/transcriptions", "/v1/responses", "/v1/responses"])
  }

  // MARK: Error mapping

  @Test(arguments: [
    (OpenAIReply.error(status: 401, code: "invalid_api_key"), EngineError.invalidKey),
    (OpenAIReply.error(status: 429, code: "insufficient_quota"), EngineError.quotaExceeded),
    (
      OpenAIReply.error(status: 400, code: "invalid_value", param: "languages"),
      EngineError.rejected(status: 400, code: "invalid_value", param: "languages")
    ),
    (
      OpenAIReply.error(status: 403, code: "unsupported_country_region_territory"),
      EngineError.rejected(status: 403, code: "unsupported_country_region_territory", param: nil)
    ),
    (StubTransport.Reply.response(status: 200, body: "not json"), EngineError.malformedResponse),
  ])
  func aTranscriptionFailureThatCannotSucceedOnRetryIsMappedAndNotRetried(
    reply: StubTransport.Reply, expected: EngineError
  ) async throws {
    let sleeper = SleepRecorder()
    let transport = StubTransport([reply, OpenAIReply.transcription("never reached")])
    await #expect(throws: expected) {
      try await engine(transport, sleeper: sleeper).makeNote(
        from: EngineFixture.input(audio: try EngineFixture.audioFile()))
    }
    #expect(await transport.requests.count == 1)
    #expect(await sleeper.delays.isEmpty)
  }

  @Test func aRefusalFailsAsRefused() async throws {
    let transport = StubTransport([OpenAIReply.transcription("Hello."), OpenAIReply.refusal()])
    await #expect(throws: EngineError.refused) {
      try await engine(transport).makeNote(
        from: EngineFixture.input(audio: try EngineFixture.audioFile()))
    }
  }

  @Test func anIncompleteResponseFailsWithItsReason() async throws {
    let transport = StubTransport([OpenAIReply.transcription("Hello."), OpenAIReply.incomplete()])
    await #expect(throws: EngineError.incomplete(reason: "max_output_tokens")) {
      try await engine(transport).makeNote(
        from: EngineFixture.input(audio: try EngineFixture.audioFile()))
    }
  }

  @Test func aNoteThatBreaksTheSchemaFailsAsMalformed() async throws {
    let transport = StubTransport([
      OpenAIReply.transcription("Hello."),
      OpenAIReply.extraction(["title": "Only a title"]),
    ])
    await #expect(throws: EngineError.malformedResponse) {
      try await engine(transport).makeNote(
        from: EngineFixture.input(audio: try EngineFixture.audioFile()))
    }
  }

  @Test func aLongRecordingFailsWithoutCallingOpenAIWhileNoLongModelIsConfigured()
    async throws
  {
    let transport = StubTransport([])
    let audio = try EngineFixture.audioFile()
    let base = EngineFixture.input(audio: audio)
    let meeting = EngineInput(
      noteID: base.noteID, segments: base.segments, durationMilliseconds: 600_000, mode: .auto,
      recordedAt: base.recordedAt, timeZone: base.timeZone, vocabulary: [])
    await #expect(throws: EngineError.noExtractionModel) {
      try await engine(transport).makeNote(from: meeting)
    }
    #expect(await transport.requests.isEmpty)
  }
}
