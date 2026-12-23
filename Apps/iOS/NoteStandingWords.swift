import EngineKit
import NoteKit
import PipelineKit
import SwiftUI

extension EngineSetup {
  /// Where a Note stands with the Engine as it is now.
  func standing(of note: Note) -> NoteStanding {
    NoteStanding(note, block: block, keySaved: hasOpenAIKey)
  }
}

extension NoteStanding.Reason {
  /// The few words a Note's row and its screen's heading share.
  var words: String {
    switch self {
    case .status(let status): status.wearerLabel()
    case .blocked(let block): block.waitingText()
    case .waitingForConnection: String(localized: "Waiting for connection")
    case .retrying(let date):
      String(localized: "Trying again at \(date.formatted(date: .omitted, time: .shortened))")
    case .failed(let problem): problem.rowText()
    }
  }
}

extension NoteStanding.Explanation {
  var text: Text {
    switch self {
    case .stillRecording: Text("Your Watch is still recording.")
    case .stillArriving(from: .watch): Text("Your Watch is still sending the Recording.")
    case .stillArriving(from: .iPhone): Text("This iPhone is still recording.")
    case .stillArriving(from: .imported): Text("The file is still being imported.")
    case .blocked(let block): Text(block.explanation())
    case .problem(let problem): Text(problem.wearerText())
    case .audioKept: Text("The audio is still on this iPhone.")
    case .keyWouldHelp: Text("With your OpenAI key, OpenAI takes over when this iPhone can’t.")
    }
  }
}

/// The one button that does something about a Note that is not ready, on its
/// row, its screen and in their menus.
struct NoteFixButton: View {
  let fix: NoteStanding.Fix
  let note: Note
  /// Whether the button names what is reviewed: not on a row, which is narrow.
  var isFull = true
  @Environment(\.noteCommands) private var commands
  @Environment(\.openRemedy) private var openRemedy

  var body: some View {
    switch fix {
    case .retry:
      Button("Retry", systemImage: "arrow.clockwise") {
        let noteID = note.id
        Task { await commands.retry(noteID: noteID) }
      }
      .accessibilityIdentifier("Retry \(note.id.uuidString)")
    case .setup(let remedy):
      Button(
        isFull ? remedy.fullTitle() : remedy.title(), systemImage: remedy.systemImage
      ) { openRemedy.wrappedValue = remedy }
    }
  }
}

extension SetupRemedy {
  /// The glyph where the remedy is a row or a menu item.
  var systemImage: String {
    switch self {
    case .addKey, .replaceKey: "key"
    case .review: "hand.raised"
    case .openSettings: "gearshape"
    }
  }
}

extension EnvironmentValues {
  /// The remedy whose screen is open over the Notes, shown once at their root
  /// whichever screen asked for it, so two never open at once.
  @Entry var openRemedy: Binding<SetupRemedy?> = .constant(nil)
}

extension View {
  /// The screen of `remedy` as a sheet, while there is one.
  func remedySheet(_ remedy: Binding<SetupRemedy?>) -> some View {
    sheet(item: remedy) { RemedyView(remedy: $0) }
  }
}

/// Where a remedy is carried out: the OpenAI key's page, which shows the
/// changed disclosure while it waits for agreement, or Settings.
private struct RemedyView: View {
  let remedy: SetupRemedy
  @State private var settingsPath: [SettingsPage] = []

  var body: some View {
    switch remedy {
    case .addKey, .review: EngineSetupView()
    case .replaceKey: EngineSetupView(isReplacing: true)
    case .openSettings: SettingsView(path: $settingsPath)
    }
  }
}
