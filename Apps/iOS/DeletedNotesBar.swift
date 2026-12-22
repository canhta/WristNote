import DesignKit
import SwiftUI

/// What was just deleted, above the bottom bar, with Undo, as Mail offers it
/// (DESIGN.md, iPhone Notes): "Note Deleted" leading and Undo trailing, on
/// glass, for the Undo window. At accessibility sizes Undo goes under the
/// words. VoiceOver hears it said when it shows.
struct DeletedNotesBar: View {
  let count: Int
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

  private var message: String {
    count == 1 ? String(localized: "Note Deleted") : String(localized: "\(count) Notes Deleted")
  }
}
