import SwiftUI

/// The optional calendar step: the switch that lets a Note take the title and
/// attendees of the event it was recorded in.
struct CalendarSettingsView: View {
  @Environment(CalendarSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(
            "Use Calendar Events",
            isOn: Binding(
              get: { model.isOn },
              set: { wantsOn in Task { await model.turn(on: wantsOn) } }
            ))
        } footer: {
          Text(
            "A Note recorded during an event shows its title and attendees, and the attendees' names are sent to the Engine, with your audio, as spelling hints. Notes from the same repeating event are grouped into a Series. Without this, everything else works the same."
          )
        }
        if let problem = model.problem {
          Section { Text(problem).foregroundStyle(.red) }
        }
      }
      .navigationTitle("Calendar")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
  }
}
