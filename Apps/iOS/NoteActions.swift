import DesignKit
import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// What the Wearer does to whole Notes, from a row's swipe and context menu,
/// from several selected Notes, or from the Note's More menu: rename, copy and
/// delete; and, for a Note whose key OpenAI refused, replace the key. Each goes through `NoteCommands`. Deleting a Note that still has
/// its Recording asks first, since the audio goes too, here and on the Watch.
@MainActor @Observable
final class NoteActions {
  /// The Note being renamed, and the title typed so far.
  var renaming: Note?
  var title = ""
  /// The Notes waiting for the Wearer to confirm their deletion.
  var deleting: [Note] = []
  /// Whether the OpenAI key's page is open, to replace a refused key.
  var isReplacingKey = false
  /// Counts deletions, for their haptic.
  private(set) var deletions = 0
  /// Called with the IDs of Notes once they are deleted.
  @ObservationIgnored var onDelete: ([UUID]) -> Void = { _ in }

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

  /// Deletes at once a Note whose audio is already gone; otherwise asks.
  func delete(_ notes: [Note], with commands: NoteCommands) {
    guard !notes.isEmpty else { return }
    if notes.count == 1, notes[0].recording?.hasAudio != true {
      perform(notes, with: commands)
    } else {
      deleting = notes
    }
  }

  func confirmDelete(with commands: NoteCommands) {
    let notes = deleting
    deleting = []
    perform(notes, with: commands)
  }

  private func perform(_ notes: [Note], with commands: NoteCommands) {
    let noteIDs = notes.map(\.id)
    deletions += 1
    onDelete(noteIDs)
    Task {
      for noteID in noteIDs { await commands.delete(noteID: noteID) }
    }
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
  /// The rename alert, the delete confirmation and the key's page of
  /// `actions`.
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
      .confirmationDialog(
        actions.deleting.count == 1
          ? Text("Delete Note?") : Text("Delete \(actions.deleting.count) Notes?"),
        isPresented: Binding(
          get: { !actions.deleting.isEmpty }, set: { if !$0 { actions.deleting = [] } }),
        titleVisibility: .visible
      ) {
        Button("Delete", role: .destructive) { actions.confirmDelete(with: commands) }
      } message: {
        if actions.deleting.count == 1 {
          Text("The Recording is deleted too, here and on Apple Watch.")
        } else {
          Text("The Recordings are deleted too, here and on Apple Watch.")
        }
      }
      .sheet(isPresented: $actions.isReplacingKey) { EngineSetupView(isReplacing: true) }
      .sensoryFeedback(Haptic.deleted.feedback, trigger: actions.deletions)
  }
}
