import NoteKit
import SwiftUI

/// First run: notifications, the Engine, then the optional Calendar and
/// Reminders, each shown in the settings sheet it is also reachable from.
struct OnboardingView: View {
  @Environment(OnboardingModel.self) private var model
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(CalendarSetupModel.self) private var calendarSetup
  @Environment(RemindersSetupModel.self) private var remindersSetup
  @Environment(\.dismiss) private var dismiss
  @State private var isSettingUpEngine = false
  @State private var isChoosingCalendar = false
  @State private var isChoosingReminders = false

  var body: some View {
    NavigationStack {
      Form {
        switch model.step {
        case .permissions, nil: permissions
        case .engine: engine
        case .calendarAndReminders: calendarAndReminders
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(model.step?.isOptional == true ? "Done" : "Continue") {
            Task { await advance() }
          }
          .disabled(!model.canAdvance(engineReady: engineSetup.isReady))
        }
      }
    }
    .interactiveDismissDisabled()
    .sheet(isPresented: $isSettingUpEngine) { EngineSetupView() }
    .sheet(isPresented: $isChoosingCalendar) { CalendarSettingsView() }
    .sheet(isPresented: $isChoosingReminders) { RemindersSettingsView() }
  }

  private var title: String {
    switch model.step {
    case .permissions, nil: "Welcome"
    case .engine: "Engine"
    case .calendarAndReminders: "Calendar & Reminders"
    }
  }

  private func advance() async {
    await model.advance()
    if model.isFinished { dismiss() }
  }

  private var permissions: some View {
    Section {
      Label("Notifications", systemImage: "bell.badge")
        .font(.headline)
      Text(
        "A Note is announced by a notification, which also reaches your Watch. Continue asks to send you notifications. The Watch asks for the microphone the first time you record."
      )
    }
  }

  private var engine: some View {
    Section {
      Label("OpenAI", systemImage: "key")
        .font(.headline)
      Text("Recordings wait on this iPhone until an Engine can turn them into Notes.")
      Button(engineSetup.isReady ? "OpenAI Key Saved" : "Add Your OpenAI Key") {
        isSettingUpEngine = true
      }
    }
  }

  private var calendarAndReminders: some View {
    Section {
      Text("Both are optional. Everything else works the same without them.")
      Button {
        isChoosingCalendar = true
      } label: {
        LabeledContent("Calendar", value: calendarSetup.isOn ? "On" : "Off")
      }
      Button {
        isChoosingReminders = true
      } label: {
        LabeledContent("Reminders", value: remindersSetup.isOn ? "On" : "Off")
      }
    }
  }
}
