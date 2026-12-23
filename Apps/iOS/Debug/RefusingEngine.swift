#if DEBUG
  import EngineKit
  import Foundation
  import NoteKit

  /// Launching with `-refuseNotes` makes every Note this launch fail as if
  /// the model declined it, at no cost: the UI tests' Failed Note, which a
  /// later launch retries with the real Engine.
  struct RefusingEngine: Engine {
    static let launchArgument = "-refuseNotes"

    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }

    func makeNote(from input: EngineInput) async throws -> EngineResult {
      throw EngineError.refused
    }

    func extractNote(from transcript: [Segment], input: EngineInput) async throws
      -> EngineResult
    {
      throw EngineError.refused
    }

    func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
      throw EngineError.refused
    }

    func answer(_ input: QuestionInput) async throws -> AnswerResult {
      throw EngineError.refused
    }
  }
#endif
