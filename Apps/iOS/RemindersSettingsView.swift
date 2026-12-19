import DesignKit
import DestinationKit
import SwiftUI

/// The Reminders Destination's settings: the off switch and the list that
/// receives the Wearer's to-dos.
struct RemindersSettingsView: View {
  @Environment(RemindersSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(
            "Add to Reminders Automatically",
            isOn: Binding(
              get: { model.isOn },
              set: { wantsOn in Task { await model.turn(on: wantsOn) } }
            ))
        } footer: {
          Text(
            "Commitments and Tasks, or the kinds a Note's Template chooses, are added once each, with their due date and time and a link back to the Note. You allow access to Reminders once."
          )
        }
        if model.isOn {
          Section("List") {
            Picker(
              "List",
              selection: Binding(
                get: { model.chosenListID },
                set: { model.choose(listID: $0) }
              )
            ) {
              Text("Default List").tag(String?.none)
              ForEach(model.lists) { list in
                Text(list.title).tag(Optional(list.id))
              }
            }
            .pickerStyle(.inline)
            .labelsHidden()
          }
        }
        if let problem = model.problem {
          Section { ProblemLabel(problem) }
        }
      }
      .task { await model.load() }
      .sheetTitle(Text("Reminders"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
  }
}
