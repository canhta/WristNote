import DesignKit
import SwiftUI

/// The optional calendar step: the switch that lets a Note take the title and
/// attendees of the event it was recorded in.
struct CalendarSettingsView: View {
  @Environment(CalendarSetupModel.self) private var model

  var body: some View {
    Form {
      Section {
        Toggle(
          "Use Calendar Events",
          isOn: Binding(
            get: { model.isOn },
            set: { wantsOn in Task { await model.turn(on: wantsOn) } }
          )
        )
        .tint(.green)
      } footer: {
        Text("Notes take the event's title, and its attendees' names help OpenAI spell.")
      }
      if let problem = model.problem {
        Section { ProblemLabel(problem) }
      }
    }
    .sheetTitle(Text("Calendar"))
  }
}
