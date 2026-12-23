import EngineKit

extension Transcriber where Self: NoteWriter {
  /// The Note made with both stages on this Engine, as `StagedEngine` makes
  /// it in the app, with no Template.
  public func makeNote(from input: EngineInput) async throws -> EngineResult {
    try await StagedEngine(
      transcription: [self], writing: [self], sections: .failure(.writingIsApple)
    ).makeNote(from: input)
  }
}
