import DesignKit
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
            "Notes recorded during an event show its title and attendees. Attendee names go to OpenAI with your audio, as spelling hints. Notes from a repeating event form a Series."
          )
        }
        if let problem = model.problem {
          Section { ProblemLabel(problem) }
        }
      }
      .sheetTitle(Text("Calendar"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
  }
}
