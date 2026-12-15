import DesignKit
import DestinationKit
import SwiftUI

/// The Reminders Destination's settings: the off switch and the list that
/// receives the Wearer's Commitments.
struct RemindersSettingsView: View {
  @Environment(RemindersSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(
            "Add Commitments to Reminders",
            isOn: Binding(
              get: { model.isOn },
              set: { wantsOn in Task { await model.turn(on: wantsOn) } }
            ))
        } footer: {
          Text(
            "Each Commitment is added with its due date and a link back to its Note. You allow access to Reminders once."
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
      .navigationTitle("Reminders")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
  }
}
