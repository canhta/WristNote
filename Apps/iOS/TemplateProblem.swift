import PipelineKit
import SwiftUI

extension Error {
  /// What the Wearer reads when a preview or a re-write did not work. The
  /// Note is unchanged in every case.
  var templateProblem: Text {
    switch self as? RewriteError {
    case .noEngine: Text(template: "Add your OpenAI key to try this. Nothing was changed.")
    case .noteNotReady: Text(template: "This Note isn't ready yet. Nothing was changed.")
    case .templateNotFound:
      Text(template: "This Template can't be used as it is. Nothing was changed.")
    case .emptyInstructions:
      Text(template: "Write an instruction first. Nothing was changed.")
    case nil:
      Text(template: "That didn't work. Check your connection and try again. Nothing was changed.")
    }
  }
}
