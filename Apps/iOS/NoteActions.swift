import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// What the Wearer does to whole Notes, from a row's swipe and context menu
/// or from the Note's More menu: rename and copy; and, for a Note whose key
/// OpenAI refused, replace the key. Deleting goes through `NoteDeletions`,
/// which hides a Note at once and offers Undo.
@MainActor @Observable
final class NoteActions {
  /// The Note being renamed, and the title typed so far.
  var renaming: Note?
  var title = ""
  /// Whether the OpenAI key's page is open, to replace a refused key.
  var isReplacingKey = false

  func rename(_ note: Note) {
    title = note.title
    renaming = note
  }

  func commitRename(with commands: NoteCommands) {
    guard let note = renaming else { return }
    let noteID = note.id
    let title = title
    renaming = nil
    Task { await commands.rename(noteID: noteID, to: title) }
  }

  /// Opens the OpenAI key's page; saving a key makes again the Notes it
  /// refused (`NotePipeline.engineBecameReady`).
  func replaceKey() {
    isReplacingKey = true
  }

  /// The Note as the share sheet sends it, on the pasteboard.
  static func copy(_ note: Note) {
    UIPasteboard.general.string = ShareText.format(Delivery(note))
  }
}

extension View {
  /// The rename alert and the key's page of `actions`.
  func noteActions(_ actions: NoteActions) -> some View {
    modifier(NoteActionsModifier(actions: actions))
  }
}

private struct NoteActionsModifier: ViewModifier {
  @Bindable var actions: NoteActions
  @Environment(\.noteCommands) private var commands

  func body(content: Content) -> some View {
    content
      .alert(
        "Rename Note",
        isPresented: Binding(
          get: { actions.renaming != nil }, set: { if !$0 { actions.renaming = nil } })
      ) {
        TextField("Title", text: $actions.title)
          .submitLabel(.done)
        Button("Cancel", role: .cancel) { actions.renaming = nil }
        Button("Save") { actions.commitRename(with: commands) }
          .disabled(actions.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .sheet(isPresented: $actions.isReplacingKey) { EngineSetupView(isReplacing: true) }
  }
}
