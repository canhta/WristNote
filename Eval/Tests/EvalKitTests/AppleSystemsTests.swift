import EngineKit
import Foundation
import NoteKit
import Synchronization
import TestScratch
import Testing

@testable import EvalKit

/// Both stages of an Engine that remembers the language it was made for.
private struct LanguageStages: Transcriber, NoteWriter {
  let language: SpokenLanguage
  let made: @Sendable (SpokenLanguage) -> Void

  var name: EngineName { .apple }

  func transcribe(_ input: EngineInput) async throws -> Transcription {
    made(language)
    return Transcription(segments: [], usage: .none)
  }

  func checkCanWrite(_ input: EngineInput) throws {}

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    EngineResult(draft: EvalFixture.draft(commitment: "Send the deck."), usage: .none)
  }

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  func answer(_ input: QuestionInput) async throws -> AnswerResult { throw EngineError.refused }
}

/// The systems Eval scores: each stage on Apple or OpenAI (ADR-0004).
@Suite struct AppleSystemsTests {
  private func input(_ name: String) -> EngineInput {
    EngineInput(
      noteID: Evaluation.noteID(forRecording: name), segments: [], durationMilliseconds: 1000,
      mode: .memo, recordedAt: Date(), timeZone: .gmt, vocabulary: [])
  }

  @Test func eachFixtureIsTranscribedInItsOwnLanguageUnlessTheRunNamesOne() async throws {
    let heard = Mutex<[SpokenLanguage]>([])
    func engine(fallback: SpokenLanguage, languages: [UUID: SpokenLanguage])
      -> FixtureLanguageAppleEngine
    {
      FixtureLanguageAppleEngine(languages: languages, fallback: fallback) { language in
        LanguageStages(language: language) { made in heard.withLock { $0.append(made) } }
      }
    }
    let languages = [
      Evaluation.noteID(forRecording: "memo-vi"): SpokenLanguage.vietnamese,
      Evaluation.noteID(forRecording: "memo-en"): .english,
    ]
    let perFixture = engine(fallback: .english, languages: languages)

    _ = try await perFixture.transcribe(input("memo-vi"))
    _ = try await perFixture.transcribe(input("memo-en"))
    _ = try await perFixture.transcribe(input("memo-unknown"))
    _ = try await engine(fallback: .vietnamese, languages: [:]).transcribe(input("memo-en"))

    #expect(heard.withLock { $0 } == [.vietnamese, .english, .english, .vietnamese])
  }

  @Test func theLanguagesOfTheDevFixturesAreTheirGoldNotesExpectedLanguages() throws {
    let root = TestScratch.path("fixtures")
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

  @Test(arguments: [
    (EngineName.openAI, EngineName.openAI), (.apple, .apple), (.openAI, .apple), (.apple, .openAI),
  ])
  func everyStageCombinationIsASystem(_ transcription: EngineName, _ extraction: EngineName)
    throws
  {
    let text =
      "transcription=\(transcription == .apple ? "apple" : "openai"),extraction=\(extraction == .apple ? "apple" : "openai")"
    let system = try SystemSpec(text)
    let configuration = try system.apply(to: EvalOptions([])).configuration()

    #expect(configuration.transcriptionEngine == transcription)
    #expect(configuration.writingEngine == extraction)
    let flags = [
      "--transcribe-with", transcription == .apple ? "apple" : "openai",
      "--extract-with", extraction == .apple ? "apple" : "openai",
    ]
    #expect(try EvalOptions(flags).configuration() == configuration)
  }

  @Test func appleExtractionTakesNoOpenAIExtractionSetting() throws {
    #expect(throws: EvalOptions.AppleExtractionIsFixed.self) {
      try SystemSpec("extraction=apple,extraction-model=gpt-5.4-mini").apply(to: EvalOptions([]))
        .configuration()
    }
    #expect(
      try SystemSpec("transcription=apple,extraction-model=gpt-5.4-mini").apply(
        to: EvalOptions([])
      )
      .configuration().extractionPrompt == .noteExtraction)
    #expect(throws: SystemSpec.Invalid.self) { try SystemSpec("transcription=gemini") }
  }

  @Test func aComparisonNamesTheStagesInItsSystems() throws {
    let compared = try CompareOptions(
      ["transcription=apple,extraction=apple", "current", "--spoken-language", "vi"])

    #expect(
      compared.options(of: .a).stages == EvalStages(transcription: .apple, extraction: .apple))
    #expect(compared.options(of: .b).stages == EvalStages())
    #expect(compared.shared.spokenLanguage == .vietnamese)
    #expect(throws: EvalOptions.StagesInSystems.self) {
      try CompareOptions(["current", "current", "--extract-with", "apple"])
    }
  }

  @Test func aRunNamesWhereEachStageRanAndWithWhichModelsAndPrompts() throws {
    let mixed = RunDescription(
      engine: EvalStages(transcription: .openAI, extraction: .apple).name,
      configuration: try EvalOptions(["--extract-with", "apple"]).configuration(),
      keywords: true, runs: 1)

    #expect(mixed.engine == "OpenAI transcription, Apple extraction")
    #expect(mixed.transcriptionModel == ModelConfiguration.current.transcription.id)
    #expect(mixed.memoExtractionModel == ModelConfiguration.appleOnDevice.id)
    #expect(mixed.languages == ModelConfiguration.current.transcriptionLanguages)
    #expect(
      mixed.prompts == [
        Prompt.appleNoteExtraction.id, Prompt.appleNoteMerge.id, Prompt.transcriptionContext.id,
      ])
    let apple = RunDescription(
      engine: "Apple",
      configuration: try EvalOptions(["--transcribe-with", "apple", "--extract-with", "apple"])
        .configuration(), keywords: true, runs: 1)
    #expect(apple.transcriptionModel == ModelConfiguration.appleSpeech.id)
    #expect(apple.languages == ["en", "vi"])
  }
}
