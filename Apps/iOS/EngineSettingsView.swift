import DesignKit
import EngineKit
import NoteKit
import SwiftUI

/// Where each stage of making a Note runs (ADR-0004): transcription and
/// writing, each Automatic, on this iPhone, or OpenAI. Choosing OpenAI
/// without a key asks for it.
struct EngineSettingsView: View {
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var isSettingUpKey = false

  var body: some View {
    @Bindable var model = model
    NavigationStack {
      Form {
        Section {
          Picker("Transcription", selection: stage(\.transcription)) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("On This iPhone").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          }
          if hearsOnDevice {
            Picker("Spoken Language", selection: $model.settings.spokenLanguage) {
              Text("English").tag(SpokenLanguage.english)
              Text("Tiếng Việt").tag(SpokenLanguage.vietnamese)
            }
          }
        } footer: {
          Text(
            "On this iPhone is free, nothing leaves it, and it hears the spoken language you choose. OpenAI hears accents and mixed English and Vietnamese better, and is billed to your key. Automatic uses OpenAI with your key, and this iPhone without one."
          )
        }
        Section {
          Picker("Writing", selection: stage(\.writing)) {
            Text("Automatic").tag(StageSetting.automatic)
            Text("Apple Intelligence").tag(StageSetting.apple)
            Text("OpenAI").tag(StageSetting.openAI)
          }
        } footer: {
          Text(
            "Apple Intelligence writes Notes on this iPhone, free and private. OpenAI writes them with your key, billed per Note, and follows your Templates. Automatic uses Apple Intelligence, and OpenAI with your key when it can't."
          )
        }
        Section {
          if model.hasOpenAIKey {
            Button("OpenAI Key Saved", systemImage: "key.fill") { isSettingUpKey = true }
          } else {
            Button("Add Your OpenAI Key", systemImage: "key") { isSettingUpKey = true }
          }
        }
        if let blockText = model.blockText {
          Section { ProblemLabel(blockText) }
        }
      }
      .navigationTitle("Transcription and Writing")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
      .sheet(isPresented: $isSettingUpKey) { EngineSetupView() }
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
