import EngineKit
import Foundation
import NoteKit

/// The Apple Engine as Eval runs it: each fixture is transcribed in its own
/// language, as the Wearer who spoke it would have it (their preferred
/// language), unless the run names one language for all.
public struct FixtureLanguageAppleEngine: Engine {
  /// The language of each Recording, by the note ID Eval runs it under.
  public let languages: [UUID: SpokenLanguage]
  /// For a Recording with no language listed.
  public let fallback: SpokenLanguage
  private let make: @Sendable (SpokenLanguage) -> any Engine

  public var takesTemplate: Bool { false }

  public init(
    languages: [UUID: SpokenLanguage], fallback: SpokenLanguage,
    make: @escaping @Sendable (SpokenLanguage) -> any Engine = {
      AppleEngine(spokenLanguage: $0)
    }
  ) {
    self.languages = languages
    self.fallback = fallback
    self.make = make
  }

  private func engine(for noteID: UUID) -> any Engine {
    make(languages[noteID] ?? fallback)
  }

  public func makeNote(from input: EngineInput) async throws -> EngineResult {
    try await engine(for: input.noteID).makeNote(from: input)
  }

  public func extractNote(from transcript: [Segment], input: EngineInput) async throws
    -> EngineResult
  {
    try await engine(for: input.noteID).extractNote(from: transcript, input: input)
  }

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    try await engine(for: input.noteID).answer(input)
  }
}

/// An Engine that hears the audio with the OpenAI Engine's transcription
/// (`gpt-transcribe`, live) and writes the Note with another Engine: the
/// Apple Engine's extraction on OpenAI's transcription
/// (`--transcription openai`), so a run splits the Item F1 lost to
/// transcription from the Item F1 lost to extraction.
public struct OpenAITranscribedEngine: Engine {
  public let transcriber: OpenAIEngine
  public let writer: any Engine

  public var takesTemplate: Bool { writer.takesTemplate }

  public init(transcriber: OpenAIEngine, writer: any Engine) {
    self.transcriber = transcriber
    self.writer = writer
  }

  public func makeNote(from input: EngineInput) async throws -> EngineResult {
    let transcription = try await transcriber.transcribe(
      input.segments, vocabulary: input.vocabulary, for: input.noteID)
    let written = try await writer.extractNote(from: transcription.segments, input: input)
    return EngineResult(
      draft: written.draft,
      usage: Usage(audioSeconds: transcription.audioSeconds, tokensByModel: [:])
        .adding(written.usage))
  }

  public func extractNote(from transcript: [Segment], input: EngineInput) async throws
    -> EngineResult
  {
    try await writer.extractNote(from: transcript, input: input)
  }

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    try await writer.answer(input)
  }
}

extension Evaluation {
  /// The language each fixture under `folder` is transcribed in by the Apple
  /// Engine, by the note ID it runs under: the language its gold Note is
  /// expected in, the one its speaker mostly spoke.
  public static func spokenLanguages(in folder: URL) throws -> [UUID: SpokenLanguage] {
    let evaluation = Evaluation(fixtures: folder, configuration: .apple)
    guard let names = try? evaluation.fixtureNames() else { return [:] }
    var languages: [UUID: SpokenLanguage] = [:]
    for name in names {
      let fixture = try evaluation.fixture(in: folder.appending(path: name))
      languages[noteID(forRecording: fixture.audio.deletingLastPathComponent().lastPathComponent)] =
        fixture.gold.expectedLanguage
    }
    return languages
  }
}
