import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// What the Wearer does to whole Notes, from a row's swipe and context menu
/// or from the Note's More menu: rename and copy. Deleting goes through
/// `Deletions`, which hides a Note at once and offers Undo.
@MainActor @Observable
final class NoteActions {
  /// The Note being renamed, and the title typed so far.
  var renaming: Note?
  var title = ""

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

  /// What the share sheet would send of the Note, on the pasteboard.
  static func copy(_ note: Note, _ content: ShareContent) {
    UIPasteboard.general.string = ShareText.format(note, content)
  }
}

extension View {
  /// The rename alert of `actions`.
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
  }
}
