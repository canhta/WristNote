import DesignKit
import SwiftUI

/// Every place a Note can go by itself, each off until the Wearer turns it
/// on: a row per Destination, with its page.
struct SendingSettingsView: View {
  @Environment(RemindersSetupModel.self) private var reminders
  @Environment(WebhookSetupModel.self) private var webhook

  var body: some View {
    List {
      Section {
        NavigationLink(value: SettingsPage.reminders) {
          LabeledContent("Reminders") { state(isOn: reminders.isOn) }
        }
        NavigationLink(value: SettingsPage.webhook) {
          LabeledContent("Webhook") {
            if webhook.host == nil {
              Text("Add")
            } else {
              state(isOn: webhook.isOn)
            }
          }
        }
      } footer: {
        Text("A webhook starts an automation in another service when a Note is ready.")
      }
    }
    .sheetTitle(Text("Send Notes Automatically"))
  }

  @ViewBuilder private func state(isOn: Bool) -> some View {
    if isOn { Text("On") } else { Text("Off") }
  }
}
