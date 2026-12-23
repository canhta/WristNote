import EngineKit
import NoteKit
import PipelineKit
import SwiftUI

extension Error {
  /// What the Wearer reads when a preview or a re-write did not work. The
  /// Note is unchanged in every case.
  var templateProblem: Text {
    switch self as? RewriteError {
    case .blocked(let block): Text(block.reason())
    case .noteNotReady: Text(template: "This Note isn’t ready yet. Nothing was changed.")
    case .nothingHeard: Text("No words heard.")
    case .nothingWritten:
      Text(template: "No sections were written. Nothing was changed.")
    case .templateNotFound:
      Text(template: "This Template can’t be used. Nothing was changed.")
    case .emptyInstructions:
      Text(template: "Write an instruction first.")
    case .unavailable, nil: Text(noteProblem.wearerText())
    }
  }

  /// What the Wearer does so the preview or re-write can work; nil when
  /// trying again is all there is.
  func templateRemedy(keySaved: Bool) -> SetupRemedy? {
    if case .blocked(let block) = self as? RewriteError { return block.remedy }
    return noteProblem.remedy(keySaved: keySaved)
  }
}
