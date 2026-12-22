import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// What was just deleted, above the bottom bar of whichever screen is open,
/// with Undo, as Mail offers it (DESIGN.md, iPhone Notes): "Note Deleted" or
/// the to-do's kind ("Task Deleted") leading and Undo trailing, on glass, for
/// the Undo window. At accessibility sizes Undo goes under the words.
/// VoiceOver hears it said when it shows.
struct DeletionUndoBar: View {
  let offer: Deletions.Offer
  let undo: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
      : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
    layout {
      Text(message)
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      Button("Undo", action: undo)
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.bordered)
    }
    .padding(.vertical, Spacing.s)
    .padding(.horizontal, Spacing.l)
    .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
    .onAppear { AccessibilityNotification.Announcement(message).post() }
  }

  /// The Notes deleted, counted, or the to-do by its kind's name.
  private var message: String {
    if offer.deleted.count == 1, case .toDo(let kind, _, _) = offer.deleted[0] {
      switch kind {
      case .commitment: return String(localized: "Commitment Deleted")
      case .ask: return String(localized: "Ask Deleted")
      // Only to-dos are deleted from a Note: any other is a Task.
      default: return String(localized: "Task Deleted")
      }
    }
    let count = offer.deleted.count
    return count == 1
      ? String(localized: "Note Deleted") : String(localized: "\(count) Notes Deleted")
  }
}

extension Deletions {
  /// Deletes Notes, with Undo on the bar and as the window's Undo (shake).
  func delete(notes noteIDs: [UUID], undoManager: UndoManager?) {
    delete(
      noteIDs.map { .note($0) }, undoManager: undoManager,
      actionName: String(localized: "Delete"))
  }

  /// Deletes a wrong to-do from its Note, with Undo on the bar and as the
  /// window's Undo (shake).
  func delete(toDo item: Item, undoManager: UndoManager?) {
    guard let note = item.note else { return }
    delete(
      [.toDo(item.kind, position: item.position, noteID: note.id)], undoManager: undoManager,
      actionName: String(localized: "Delete"))
  }
}
