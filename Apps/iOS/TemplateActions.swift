import NoteKit
import PipelineKit
import SwiftUI

/// What the Templates screens ask of the pipeline: a preview of a Template on
/// a Note, and a re-write of a Note with one. Both use the Wearer's OpenAI key.
struct TemplateActions: Sendable {
  let preview: @Sendable (UUID, Template) async throws -> NotePreview
  let rewrite: @Sendable (UUID, TemplateRewrite) async throws -> Void
}

extension TemplateActions {
  /// With no pipeline to ask, such as when Chunks cannot be received.
  static let unavailable = TemplateActions(
    preview: { _, _ in throw RewriteError.noEngine },
    rewrite: { _, _ in throw RewriteError.noEngine })
}

extension EnvironmentValues {
  @Entry var templateActions = TemplateActions.unavailable
}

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
