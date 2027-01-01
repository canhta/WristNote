import DesignKit
import EngineKit
import NoteKit
import SwiftUI

/// A page of Settings, pushed from its top level.
enum SettingsPage: Hashable {
  case openAIKey, profile, sending, reminders, webhook, calendar, rules, templates, doubleTap,
    privacy, acknowledgements
}

/// Every setting on one screen, as in Apple's apps (DESIGN.md, iPhone
/// Settings): OpenAI first, the key and where each stage of making a Note
/// runs (ADR-0004), then a row per page.
struct SettingsView: View {
  @Binding var path: [SettingsPage]
  @Environment(EngineSetup.self) private var model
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
              if model.block == .openAIKeyUnreadable {
                EmptyView()
              } else if model.needsAgreement {
                // Saved, but not used until the Wearer agrees again.
                Text(SetupRemedy.review.title())
              } else if model.hasOpenAIKey {
                Text("Saved")
              } else {
                Text("Add")
              }
            }
          }
          if let block = model.block, block == .openAIKeyUnreadable {
            // The problem, then its action as a whole row led by its glyph.
            ProblemLabel(Text(block.reason()))
            Button("Try Again", systemImage: "arrow.clockwise") { model.refresh() }
          }
        }
        Section {
          Picker("Transcription", selection: transcription) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("On This iPhone").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          }
          .tint(.secondary)
          // While this iPhone transcribes: it hears one language, the
          // Wearer's choice, never the interface's (#107).
          if model.plans.transcription.engines == [.apple] {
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
          Picker("Writing", selection: writing) {
            Text("Automatic").tag(WritingSetting.automatic)
            Text("Apple Intelligence").tag(WritingSetting.apple)
            Text("OpenAI").tag(WritingSetting.openAI)
            Text("Transcript Only").tag(WritingSetting.transcriptOnly)
          }
          .tint(.secondary)
        } footer: {
          switch model.settings.writing {
          case .automatic, .apple: Text("Templates need OpenAI.")
          case .openAI: EmptyView()
          case .transcriptOnly: Text("No summary or to-dos.")
          }
        }
        // What can't run, under the stages that say where it runs; a step of
        // setup, not a problem, opens the key's page and is said plainly, as
        // on the Notes list.
        if let block = model.block, block != .openAIKeyUnreadable {
          Section {
            if block.isProblem {
              ProblemLabel(Text(block.explanation()))
            } else {
              NavigationLink(block.explanation(), value: SettingsPage.openAIKey)
            }
          }
        }
        Section {
          Toggle("Meeting Start Sound", isOn: $playsStartSound)
            .tint(.green)
        } footer: {
          Text("For meetings recorded on this iPhone.")
        }
        Section {
          NavigationLink("Profile", value: SettingsPage.profile)
          NavigationLink("Calendar", value: SettingsPage.calendar)
          NavigationLink("Send Notes Automatically", value: SettingsPage.sending)
          NavigationLink("Rules", value: SettingsPage.rules)
          NavigationLink(value: SettingsPage.templates) { Text(template: "Templates") }
        }
        Section {
          NavigationLink("Double Tap", value: SettingsPage.doubleTap)
          NavigationLink("Privacy", value: SettingsPage.privacy)
          NavigationLink("Acknowledgements", value: SettingsPage.acknowledgements)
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
        case .sending: SendingSettingsView()
        case .reminders: RemindersSettingsView()
        case .webhook: WebhookSettingsView()
        case .calendar: CalendarSettingsView()
        case .rules: RulesSettingsView()
        case .templates: TemplateLibraryView()
        case .doubleTap: DoubleTapSettingsView()
        case .privacy: PrivacySettingsView()
        case .acknowledgements: AcknowledgementsView()
        }
      }
    }
  }

  /// Where transcription runs; choosing OpenAI without a key opens the key's
  /// page.
  private var transcription: Binding<StageSetting> {
    Binding {
      model.settings.transcription
    } set: { setting in
      model.settings.transcription = setting
      if setting == .openAI { askForKey() }
    }
  }

  /// Where writing runs, or that nothing is written; OpenAI as above.
  private var writing: Binding<WritingSetting> {
    Binding {
      model.settings.writing
    } set: { setting in
      model.settings.writing = setting
      if setting == .openAI { askForKey() }
    }
  }

  private func askForKey() {
    if !model.hasOpenAIKey { path.append(.openAIKey) }
  }
}
