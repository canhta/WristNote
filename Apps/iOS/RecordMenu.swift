import CaptureKit
import DesignKit
import NoteKit
import SwiftUI

/// The Notes screen's primary action (DESIGN.md, iPhone Notes): a tap records
/// on this iPhone in Auto, as Record on the Watch does; holding it offers
/// a Mode.
struct RecordMenu: View {
  @Environment(RecordingSession.self) private var recording

  var body: some View {
    // A button, not a Menu: only a button takes the toolbar's prominent lime
    // glass and its title, black on the lime. The Modes are its context menu.
    Button {
      record(.auto)
    } label: {
      Label("Record", systemImage: "mic.fill")
        .labelStyle(.titleAndIcon)
        .foregroundStyle(Palette.onAccent)
    }
    .buttonStyle(.glassProminent)
    .tint(Palette.accentFill)
    .contextMenu {
      Section("Record in a Mode") {
        ForEach([Mode.memo, .meeting, .lecture], id: \.self) { mode in
          if let name = mode.wearerName() {
            Button(name, systemImage: mode.systemImage) { record(mode) }
          }
        }
      }
    }
    .accessibilityIdentifier("Record")
  }

  private func record(_ mode: Mode) {
    Task { await recording.start(mode: mode) }
  }
}
