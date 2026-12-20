import DesignKit
import EngineKit
import NoteKit
import SwiftUI

/// A page of Settings, pushed from its top level.
enum SettingsPage: Hashable {
  case profile, reminders, calendar, rules, templates, doubleTap, privacy
}

/// Every setting on one screen, as in Apple's apps (DESIGN.md, iPhone
/// Settings): OpenAI first, the key and where each stage of making a Note
/// runs (ADR-0004), then a row per page.
struct SettingsView: View {
  @Binding var path: [SettingsPage]
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var isSettingUpKey = false

  var body: some View {
    @Bindable var model = model
    NavigationStack(path: $path) {
      List {
        Section {
          Button {
            isSettingUpKey = true
          } label: {
            LabeledContent {
              Group {
                if model.hasOpenAIKey { Text("Saved") } else { Text("Add") }
              }
              .foregroundStyle(.secondary)
            } label: {
              Label {
                Text("OpenAI Key").foregroundStyle(Color.primary)
              } icon: {
                Image(systemName: "key.fill")
              }
            }
          }
        } header: {
          Text(verbatim: "OpenAI")
        } footer: {
          Text(openAIModels)
        }
        Section {
          Picker(selection: stage(\.transcription)) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("On This iPhone").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          } label: {
            Label("Transcription", systemImage: "waveform")
          }
          if hearsOnDevice {
            Picker(selection: $model.settings.spokenLanguage) {
              Text("English").tag(SpokenLanguage.english)
              Text("Tiếng Việt").tag(SpokenLanguage.vietnamese)
            } label: {
              Label("Spoken Language", systemImage: "globe")
            }
          }
        } footer: {
          Text(
            "This iPhone is free and private, and hears the Spoken Language you choose. OpenAI hears accents and mixed English and Vietnamese better, billed to your key. Automatic uses OpenAI when you have a key."
          )
        }
        Section {
          Picker(selection: stage(\.writing)) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("Apple Intelligence").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          } label: {
            Label("Writing", systemImage: "text.badge.star")
          }
        } footer: {
          Text(
            "Apple Intelligence is free and stays on this iPhone. OpenAI bills your key and follows your Templates. Automatic uses OpenAI only when Apple Intelligence can't."
          )
        }
        if let blockText = model.blockText {
          Section { ProblemLabel(blockText) }
        }
        Section {
          row(.profile, "Profile", systemImage: "person.crop.circle")
          row(.reminders, "Reminders", systemImage: "checklist")
          row(.calendar, "Calendar", systemImage: "calendar")
          row(.rules, "Rules", systemImage: "arrow.triangle.branch")
          NavigationLink(value: SettingsPage.templates) {
            Label {
              Text(template: "Templates")
            } icon: {
              Image(systemName: "doc.text")
            }
          }
        }
        Section {
          row(.doubleTap, "Double Tap", systemImage: "hand.tap")
          row(.privacy, "Privacy", systemImage: "hand.raised")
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
        case .profile: ProfileSettingsView()
        case .reminders: RemindersSettingsView()
        case .calendar: CalendarSettingsView()
        case .rules: RulesSettingsView()
        case .templates: TemplateLibraryView()
        case .doubleTap: DoubleTapSettingsView()
        case .privacy: PrivacySettingsView()
        }
      }
      .sheet(isPresented: $isSettingUpKey) { EngineSetupView() }
    }
  }

  private func row(
    _ page: SettingsPage, _ title: LocalizedStringKey, systemImage: String
  ) -> some View {
    NavigationLink(value: page) {
      Label(title, systemImage: systemImage)
    }
  }

  /// The OpenAI models the stages set to OpenAI run on, read from the one
  /// model configuration: the Wearer picks where a stage runs, never a model.
  private var openAIModels: String {
    let configuration = ModelConfiguration.current
    let writing = [configuration.memoExtraction, configuration.longExtraction]
      .compactMap { $0?.id }
      .reduce(into: [String]()) { ids, id in if !ids.contains(id) { ids.append(id) } }
      .formatted(.list(type: .and))
    return String(
      localized: "Transcribes with \(configuration.transcription.id), writes with \(writing).")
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

  /// One stage's setting; choosing OpenAI without a key asks for it.
  private func stage(_ path: WritableKeyPath<EngineSettings, StageSetting>) -> Binding<StageSetting>
  {
    Binding {
      model.settings[keyPath: path]
    } set: { setting in
      model.settings[keyPath: path] = setting
      if setting == .openAI && !model.hasOpenAIKey { isSettingUpKey = true }
    }
  }
}

/// A settings page shown on its own, from onboarding: in a stack, with the
/// close button.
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
