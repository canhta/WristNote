import CaptureKit
import DesignKit
import NoteKit
import SwiftUI

/// The Notes screen's one way to add a Note (DESIGN.md, iPhone Notes): a tap
/// records on this iPhone in Auto, as Record on the Watch does; touch and
/// hold offers a Mode, or a file to import.
struct RecordMenu: View {
  let importFile: () -> Void
  @Environment(RecordingSession.self) private var recording

  var body: some View {
    // A menu with a primary action: a tap records at once, touch and hold
    // opens the menu (a context menu on a toolbar button never opened). The
    // glyph alone, black on the toolbar's prominent lime glass, as Notes
    // draws Compose; VoiceOver reads "Record".
    Menu {
      // The menu's glyphs in the label colour: the lime below is the
      // button's fill alone, and lime glyphs can't be read on a light menu.
      Group {
        Section("Record in a Mode") {
          ForEach([Mode.memo, .meeting, .lecture], id: \.self) { mode in
            if let name = mode.wearerName() {
              Button(name, systemImage: mode.systemImage) { record(mode) }
            }
          }
        }
        Button("Import Audio File", systemImage: "square.and.arrow.down", action: importFile)
      }
      .tint(Color.primary)
    } label: {
      Label("Record", systemImage: "mic.fill")
        .labelStyle(.iconOnly)
        .foregroundStyle(Palette.onAccent)
    } primaryAction: {
      record(.auto)
    }
    .menuStyle(.button)
    .buttonStyle(.borderedProminent)
    .tint(Palette.accentFill)
    .accessibilityIdentifier("Record")
    .accessibilityAction(named: Text("Import Audio File"), importFile)
  }

  private func record(_ mode: Mode) {
    Task { await recording.start(mode: mode) }
  }
}
