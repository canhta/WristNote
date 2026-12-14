import SwiftUI

/// What saving a correction runs: fixes a misheard word in one Segment of a
/// Note's transcript and remembers the right word.
struct CorrectWord: Sendable {
  let run:
    @Sendable (_ noteID: UUID, _ segmentID: Int, _ heard: String, _ meant: String) async ->
      Void

  func callAsFunction(noteID: UUID, segmentID: Int, heard: String, meant: String) async {
    await run(noteID, segmentID, heard, meant)
  }
}

extension EnvironmentValues {
  @Entry var correctWord = CorrectWord { _, _, _, _ in }
}
