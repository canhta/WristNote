import DesignKit
import NoteKit
import SwiftUI

/// The Notes screen's primary action (DESIGN.md, iPhone Notes): a tap records
/// on this iPhone in Auto, as Record on the Watch does; holding it offers
/// a Mode, and importing an audio file.
struct RecordMenu: View {
  /// Opens the Files picker for an audio file.
  let importFile: () -> Void
  @Environment(PhoneRecordingModel.self) private var recording

  var body: some View {
    // A button, not a Menu: only a button takes the toolbar's prominent ink
    // glass and its title. The Modes are its context menu.
    Button {
      record(.auto)
    } label: {
      Label("Record", systemImage: "mic.fill")
        .labelStyle(.titleAndIcon)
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
      Button("Import Audio File", systemImage: "square.and.arrow.down", action: importFile)
    }
    .accessibilityIdentifier("Record")
  }

  private func record(_ mode: Mode) {
    Task { await recording.start(mode: mode) }
  }
}
