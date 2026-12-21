import DesignKit
import NoteKit
import SwiftUI

/// What Double Tap does on the Watch, per context.
struct DoubleTapSettingsView: View {
  @Environment(DoubleTapSettingsModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Form {
      Section {
        Picker("While Recording", selection: $model.settings.recording) {
          ForEach(RecordingDoubleTap.allCases, id: \.self) { Text($0.title) }
        }
        .tint(.secondary)
        Picker("On a Notification", selection: $model.settings.noteReady) {
          ForEach(DoubleTapSettingsModel.noteReadyChoices, id: \.self) { Text($0.title) }
        }
        .tint(.secondary)
        Picker("In a Note", selection: $model.settings.noteDetail) {
          ForEach(NoteDoubleTap.allCases, id: \.self) { Text($0.title) }
        }
        .tint(.secondary)
      } footer: {
        Text("Needs Apple Watch Series 9, Ultra 2, SE 3 or later.")
      }
    }
    .sheetTitle(Text("Double Tap"))
  }
}

extension RecordingDoubleTap {
  fileprivate var title: String {
    switch self {
    case .mark: String(localized: "Mark")
    case .stop: String(localized: "Stop")
    case .pauseResume: String(localized: "Pause / Resume")
    case .off: String(localized: "Off")
    }
  }
}

extension NoteReadyDoubleTap {
  @MainActor fileprivate var title: String {
    switch self {
    case .deliver(let destination):
      DoubleTapSettingsModel.deliverButtons.first { $0.destination == destination }?.title
        ?? destination.rawValue
    case .off: String(localized: "Off")
    }
  }
}

extension NoteDoubleTap {
  fileprivate var title: String {
    switch self {
    case .nextPage: String(localized: "Next Page")
    case .off: String(localized: "Off")
    }
  }
}
