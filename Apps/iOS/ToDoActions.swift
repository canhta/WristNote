import NoteKit
import PipelineKit
import SwiftUI

/// What the iPhone Note asks of the pipeline for its to-dos: tick one off,
/// and add the ones the Wearer chose, as they edited them, to Reminders.
struct ToDoActions: Sendable {
  let markDone: @Sendable (_ noteID: UUID, _ position: Int, _ isDone: Bool) async -> Void
  let addToReminders: @Sendable (_ noteID: UUID, _ toDos: [ToDoEdit]) async -> DeliveryOutcome

  static let unavailable = ToDoActions(
    markDone: { _, _, _ in }, addToReminders: { _, _ in .failed })
}

extension EnvironmentValues {
  @Entry var toDoActions = ToDoActions.unavailable
}
