import EngineKit
import Foundation
import NoteKit
import Synchronization
import Testing

@testable import EvalKit

/// An Engine that remembers the language it was made for.
private struct LanguageEngine: Engine {
  let language: SpokenLanguage
  let made: @Sendable (SpokenLanguage) -> Void

  var takesTemplate: Bool { false }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    made(language)
    return EngineResult(draft: EvalFixture.draft(commitment: "Send the deck."), usage: .none)
  }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    try await makeNote(from: input)
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult { throw EngineError.refused }
}

@Suite struct AppleSystemsTests {
  private func input(_ name: String, segments: [SegmentAudio] = []) -> EngineInput {
    EngineInput(
      noteID: Evaluation.noteID(forRecording: name), segments: segments,
      durationMilliseconds: 1000, mode: .memo, recordedAt: Date(), timeZone: .gmt, vocabulary: [])
  }

  @Test func eachFixtureIsTranscribedInItsOwnLanguageUnlessTheRunNamesOne() async throws {
    let heard = Mutex<[SpokenLanguage]>([])
    func engine(fallback: SpokenLanguage, languages: [UUID: SpokenLanguage])
      -> FixtureLanguageAppleEngine
    {
      FixtureLanguageAppleEngine(languages: languages, fallback: fallback) { language in
        LanguageEngine(language: language) { made in heard.withLock { $0.append(made) } }
      }
    }
    let languages = [
      Evaluation.noteID(forRecording: "memo-vi"): SpokenLanguage.vietnamese,
      Evaluation.noteID(forRecording: "memo-en"): .english,
    ]
    let perFixture = engine(fallback: .english, languages: languages)

    _ = try await perFixture.makeNote(from: input("memo-vi"))
    _ = try await perFixture.makeNote(from: input("memo-en"))
    _ = try await perFixture.makeNote(from: input("memo-unknown"))
    _ = try await engine(fallback: .vietnamese, languages: [:]).makeNote(from: input("memo-en"))

    #expect(heard.withLock { $0 } == [.vietnamese, .english, .english, .vietnamese])
  }

  @Test func theLanguagesOfTheDevFixturesAreTheirGoldNotesExpectedLanguages() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for (name, language) in [("memo-a", SpokenLanguage.english), ("memo-b", .vietnamese)] {
      let folder = root.appending(path: name)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let gold = GoldNote(
        recordedAt: Date(timeIntervalSince1970: 0), timeZone: "UTC", mode: .memo,
        language: language == .english ? .english : .vietnamese, expectedLanguage: language,
        vocabulary: [], reviewed: true, items: [])
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      try encoder.encode(gold).write(to: folder.appending(path: GoldNote.fileName))
    }
    try FileManager.default.createDirectory(
      at: root.appending(path: "not-a-fixture"), withIntermediateDirectories: true)

    #expect(
      try Evaluation.spokenLanguages(in: root) == [
        Evaluation.noteID(forRecording: "memo-a"): .english,
        Evaluation.noteID(forRecording: "memo-b"): .vietnamese,
      ])
  }

  @Test func openAITranscriptionFeedsTheOtherEnginesExtraction() async throws {
    let audio = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    try Data([0, 1, 2]).write(to: audio)
    defer { try? FileManager.default.removeItem(at: audio) }
    let transport = FakeTransport([
      (
        200,
        #"{"text": "I will send the deck.", "languages": [{"code": "en"}], "usage": {"type": "duration", "seconds": 12}}"#
      )
    ])
    let writer = ExtractionRecorder()
    let engine = OpenAITranscribedEngine(
      transcriber: OpenAIEngine(apiKey: "test-key", transport: transport), writer: writer)

    let result = try await engine.makeNote(
      from: input(
        "memo-a",
        segments: [
          SegmentAudio(id: 0, audio: audio, startMilliseconds: 0, durationMilliseconds: 1000)
        ]))

    #expect(
      await writer.transcripts == [
        [
          Segment(
            id: 0, startMilliseconds: 0, durationMilliseconds: 1000, text: "I will send the deck.")
        ]
      ])
    #expect(await writer.madeFromAudio == 0)
    #expect(result.usage.audioSeconds == 12)
    #expect(result.usage.tokensByModel["gpt-6-luna"]?.output == 5)
    let sent = await transport.requests.map { $0.url?.path() }
    #expect(sent == ["/v1/audio/transcriptions"])
  }

  @Test func aComparedSystemCanBeTheAppleEngineAndNothingElse() throws {
    let apple = try SystemSpec("engine=apple")
    #expect(apple.engine == .apple)
    #expect(try apple.apply(to: EvalOptions([])).configuration() == .apple)
    #expect(try SystemSpec("current").engine == nil)
    #expect(throws: SystemSpec.Invalid.self) { try SystemSpec("engine=gemini") }
    #expect(throws: EvalOptions.AppleEngineIsFixed.self) {
      try SystemSpec("engine=apple,extraction-prompt=4").apply(to: EvalOptions([])).configuration()
    }
    let compared = try CompareOptions(["engine=apple", "current", "--spoken-language", "vi"])
    #expect(compared.options(of: .a).engine == .apple)
    #expect(compared.options(of: .b).engine == .openai)
    #expect(compared.shared.spokenLanguage == .vietnamese)
    #expect(throws: EvalOptions.AppleEngineIsFixed.self) {
      try CompareOptions(["current", "current", "--engine", "apple"])
    }
  }

  @Test func openAITranscriptionIsAnOptionForTheDevSetOnly() throws {
    #expect(try EvalOptions(["--transcription", "openai"]).transcription == .openai)
    #expect(throws: EvalOptions.InferenceOnGolden.self) {
      try EvalOptions(["--set", "golden", "--transcription", "openai"])
    }
  }

  @Test func aRunOnOpenAITranscriptionNamesItsTranscriptionModelAndSaysSo() {
    let description = RunDescription(
      engine: "Apple", configuration: .apple, keywords: true, runs: 1, transcription: .openai)
    #expect(description.transcriptionModel == ModelConfiguration.current.transcription.id)
    #expect(description.languages == ["en", "vi"])
    let text = RunRecord(
      date: Date(timeIntervalSince1970: 0), set: .dev, description: description,
      report: StatFixture.report([[true, false]]), judge: nil
    ).markdown
    #expect(text.contains("transcribed by OpenAI"))
  }
}
