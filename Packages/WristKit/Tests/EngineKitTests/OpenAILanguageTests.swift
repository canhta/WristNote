import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

/// The language a Note is written in, and the Vietnamese the Engine passes on.
@Suite struct OpenAILanguageTests {
  private func engine(_ transport: StubTransport) -> OpenAIEngine {
    OpenAIEngine(
      apiKey: "sk-test-not-a-real-key",
      transport: transport,
      retryPolicy: RetryPolicy(
        maxRetries: 0, baseDelay: .zero, jitter: { 1 }, sleep: { _ in })
    )
  }

  private func extractionMessage(
    noteLanguage: NoteLanguage, vocabulary: [String] = []
  ) async throws -> (extraction: String, transcription: String) {
    let transport = StubTransport([
      OpenAIReply.transcription("Mai gửi bản trình bày cho Lan."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    let input = EngineFixture.input(
      segments: [
        SegmentAudio(
          id: 0, audio: try EngineFixture.audioFile(), startMilliseconds: 0,
          durationMilliseconds: 21_000)
      ],
      vocabulary: vocabulary, noteLanguage: noteLanguage)
    _ = try await engine(transport).makeNote(from: input)
    let requests = await transport.requests
    let message = try #require(requests.last?.jsonBody["input"] as? String)
    return (message, try #require(requests.first).bodyText)
  }

  @Test func automaticLeavesTheLanguageToTheModelAndAddsNoLine() async throws {
    let messages = try await extractionMessage(noteLanguage: .automatic)

    #expect(!messages.extraction.contains("Note language"))
  }

  @Test(arguments: [(NoteLanguage.english, "English"), (.vietnamese, "Vietnamese")])
  func anOverrideNamesTheLanguageInTheExtractionMessage(
    language: NoteLanguage, name: String
  ) async throws {
    let messages = try await extractionMessage(noteLanguage: language)

    #expect(messages.extraction.contains("Note language: \(name)\n"))
    #expect(!messages.transcription.contains("Note language"))
  }

  @Test func theExtractionPromptStatesTheLanguageRules() throws {
    let prompt = try Prompt.noteExtraction.text()

    #expect(prompt.contains("Note language"))
    #expect(prompt.contains("dominant"))
    #expect(prompt.contains("quote"))
  }

  @Test func vietnameseKeywordsReachTranscriptionWithTheirDiacritics() async throws {
    let messages = try await extractionMessage(
      noteLanguage: .automatic, vocabulary: ["Nguyễn Đạt", "Phở Thìn"])

    #expect(messages.transcription.contains("Nguyễn Đạt"))
    #expect(messages.transcription.contains("Phở Thìn"))
  }

  @Test func aVietnameseTranscriptReachesExtractionWithItsDiacritics() async throws {
    let messages = try await extractionMessage(noteLanguage: .automatic)

    #expect(messages.extraction.contains("[0] Mai gửi bản trình bày cho Lan."))
  }

  @Test func aVietnameseQuestionReachesTheAnswerModelUnchanged() async throws {
    let transport = StubTransport([
      OpenAIReply.extraction(
        ["inTranscript": true, "answer": "Minh cần số liệu ngân sách.", "segmentIDs": [0]],
        inputTokens: 400, cachedTokens: 0, outputTokens: 40)
    ])
    let question = "Minh cần gì vào thứ Năm?"
    let result = try await engine(transport).answer(
      QuestionInput(
        noteID: UUID(), question: question,
        segments: [
          Segment(
            id: 0, startMilliseconds: 0, durationMilliseconds: 8_000,
            text: "Minh cần số liệu ngân sách trước thứ Năm.")
        ],
        recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
        timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt))

    let sent = try #require(await transport.requests.last)
    #expect((sent.jsonBody["input"] as? String)?.contains("Question: \(question)") == true)
    #expect(
      (sent.jsonBody["instructions"] as? String)?.contains("language of the question") == true)
    #expect(result.draft.text == "Minh cần số liệu ngân sách.")
  }
}
