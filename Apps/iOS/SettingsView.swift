import DesignKit
import EngineKit
import NoteKit
import SwiftUI

/// A page of Settings, pushed from its top level.
enum SettingsPage: Hashable {
  case openAIKey, profile, reminders, calendar, rules, templates, doubleTap, privacy
}

/// Every setting on one screen, as in Apple's apps (DESIGN.md, iPhone
/// Settings): OpenAI first, the key and where each stage of making a Note
/// runs (ADR-0004), then a row per page.
struct SettingsView: View {
  @Binding var path: [SettingsPage]
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @AppStorage(RecordingNotice.startSoundKey) private var playsStartSound = true

  var body: some View {
    @Bindable var model = model
    NavigationStack(path: $path) {
      List {
        // The row names OpenAI; no header says it again. A key the
        // Keychain can't read is said under it, with Try Again.
        Section {
          NavigationLink(value: SettingsPage.openAIKey) {
            LabeledContent("OpenAI Key") {
              if model.cannotReadKey {
                EmptyView()
              } else if model.hasOpenAIKey {
                Text("Saved")
              } else {
                Text("Add")
              }
            }
          }
          if model.cannotReadKey, let problem = model.setupProblem {
            // The problem, then its action as a bordered button in the label
            // colour, as every action in a list is.
            VStack(alignment: .leading, spacing: Spacing.s) {
              ProblemLabel(problem)
              Button("Try Again") { Task { await model.refresh() } }
                .buttonStyle(.bordered)
            }
          }
        }
        Section {
          Picker("Transcription", selection: stage(\.transcription)) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("On This iPhone").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          }
          .tint(.secondary)
          if hearsOnDevice {
            Picker("Spoken Language", selection: $model.settings.spokenLanguage) {
              Text("English").tag(SpokenLanguage.english)
              Text("Tiếng Việt").tag(SpokenLanguage.vietnamese)
            }
            .tint(.secondary)
          }
        } footer: {
          // Why OpenAI, said only while it isn't the choice.
          if model.settings.transcription != .openAI {
            Text("OpenAI hears accents and mixed languages better.")
          }
        }
        Section {
          Picker("Writing", selection: stage(\.writing)) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("Apple Intelligence").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          }
          .tint(.secondary)
        } footer: {
          if model.settings.writing != .openAI {
            Text("Templates need OpenAI.")
          }
        }
        // What can't run, under the stages that say where it runs.
        if !model.cannotReadKey, let problem = model.setupProblem {
          Section { ProblemLabel(problem) }
        }
        Section {
          Toggle("Meeting Start Sound", isOn: $playsStartSound)
            .tint(.green)
        } footer: {
          Text("For meetings recorded on this iPhone.")
        }
        Section {
          NavigationLink("Profile", value: SettingsPage.profile)
          NavigationLink("Reminders", value: SettingsPage.reminders)
          NavigationLink("Calendar", value: SettingsPage.calendar)
          NavigationLink("Rules", value: SettingsPage.rules)
          NavigationLink(value: SettingsPage.templates) { Text(template: "Templates") }
        }
        Section {
          NavigationLink("Double Tap", value: SettingsPage.doubleTap)
          NavigationLink("Privacy", value: SettingsPage.privacy)
        }
      }
      .sheetTitle(Text("Settings"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
      .navigationDestination(for: SettingsPage.self) { page in
        switch page {
        case .openAIKey: OpenAIKeySettingsView()
        case .profile: ProfileSettingsView()
        case .reminders: RemindersSettingsView()
        case .calendar: CalendarSettingsView()
        case .rules: RulesSettingsView()
        case .templates: TemplateLibraryView()
        case .doubleTap: DoubleTapSettingsView()
        case .privacy: PrivacySettingsView()
        }
      }
    }
  }

  /// Whether this iPhone transcribes under the setting (ADR-0004): On This
  /// iPhone, or Automatic without a key. Its transcriber hears one language,
  /// the Wearer's choice next to it, never the interface's (#107).
  private var hearsOnDevice: Bool {
    switch model.settings.transcription {
    case .apple: true
    case .automatic: !model.hasOpenAIKey
    case .openAI: false
    }
  }

  /// One stage's setting; choosing OpenAI without a key opens the key's page.
  private func stage(_ stage: WritableKeyPath<EngineSettings, StageSetting>)
    -> Binding<StageSetting>
  {
    Binding {
      model.settings[keyPath: stage]
    } set: { setting in
      model.settings[keyPath: stage] = setting
      if setting == .openAI && !model.hasOpenAIKey { path.append(.openAIKey) }
    }
  }
}

/// A settings page shown on its own, from onboarding and the Notes screen: in
/// a stack, with the close button.
struct SettingsSheet<Page: View>: View {
  @ViewBuilder let page: Page
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      page.toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
  }
}
