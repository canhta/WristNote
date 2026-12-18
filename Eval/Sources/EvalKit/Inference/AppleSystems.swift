import EngineKit
import Foundation
import NoteKit

/// The Apple Engine's stages as Eval runs them: each fixture is transcribed
/// in its own language, as the Wearer who spoke it would have it (their
/// preferred language), unless the run names one language for all.
public struct FixtureLanguageAppleEngine: Transcriber, NoteWriter {
  /// The language of each Recording, by the note ID Eval runs it under.
  public let languages: [UUID: SpokenLanguage]
  /// For a Recording with no language listed.
  public let fallback: SpokenLanguage
  private let make: @Sendable (SpokenLanguage) -> any Transcriber & NoteWriter

  public var name: EngineName { .apple }

  public init(
    languages: [UUID: SpokenLanguage], fallback: SpokenLanguage,
    make: @escaping @Sendable (SpokenLanguage) -> any Transcriber & NoteWriter = {
      AppleEngine(spokenLanguage: $0)
    }
  ) {
    self.languages = languages
    self.fallback = fallback
    self.make = make
  }

  private func engine(for noteID: UUID) -> any Transcriber & NoteWriter {
    make(languages[noteID] ?? fallback)
  }

  public func transcribe(_ input: EngineInput) async throws -> Transcription {
    try await engine(for: input.noteID).transcribe(input)
  }

  public func checkCanWrite(_ input: EngineInput) throws {
    try engine(for: input.noteID).checkCanWrite(input)
  }

  public func extractNote(from transcript: [Segment], input: EngineInput) async throws
    -> EngineResult
  {
    try await engine(for: input.noteID).extractNote(from: transcript, input: input)
  }

  public func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
    try await engine(for: input.noteID).writeSections(input)
  }

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    try await engine(for: input.noteID).answer(input)
  }
}

extension Evaluation {
  /// The language each fixture under `folder` is transcribed in by the Apple
  /// Engine, by the note ID it runs under: the language its gold Note is
  /// expected in, the one its speaker mostly spoke.
  public static func spokenLanguages(in folder: URL) throws -> [UUID: SpokenLanguage] {
    let evaluation = Evaluation(fixtures: folder, configuration: .current)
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
