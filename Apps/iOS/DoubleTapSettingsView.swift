import NoteKit
import SwiftUI

/// What Double Tap does on the Watch, per context.
struct DoubleTapSettingsView: View {
  @Environment(DoubleTapSettingsModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    @Bindable var model = model
    NavigationStack {
      Form {
        Section {
          Picker("While Recording", selection: $model.settings.recording) {
            ForEach(RecordingDoubleTap.allCases, id: \.self) { Text($0.title) }
          }
        } footer: {
          Text(
            "Works while WristNote is on the Watch's screen. Stop always shows Undo for 3 seconds, and only stops a Recording that is still capturing."
          )
        }
        Section {
          Picker("On a Note Notification", selection: $model.settings.noteReady) {
            ForEach(DoubleTapSettingsModel.noteReadyChoices, id: \.self) { Text($0.title) }
          }
        } footer: {
          Text("Add to Reminders runs on this iPhone.")
        }
        Section {
          Picker("In a Note", selection: $model.settings.noteDetail) {
            ForEach(NoteDoubleTap.allCases, id: \.self) { Text($0.title) }
          }
        } footer: {
          Text(
            "Double Tap needs an Apple Watch Series 9, Ultra 2 or SE 3, or newer. Everything also works by touch."
          )
        }
      }
      .navigationTitle("Double Tap")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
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
    case .openNote: String(localized: "Open Note")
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
