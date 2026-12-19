import DesignKit
import EngineKit
import SwiftUI

/// The OpenAI Engine's setup: what happens to the Wearer's audio, then their
/// key, which runs the stages set to OpenAI, and under Automatic transcribes
/// and writes when Apple can't (ADR-0004). Accepting and saving are one action, so no audio
/// leaves the iPhone before the disclosure is accepted.
struct EngineSetupView: View {
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var isSaving = false

  private let disclosure = OpenAIDisclosure.current()

  /// Accepts the disclosure and saves the key in one action.
  private func save() {
    Task {
      isSaving = true
      await model.accept(key: key)
      isSaving = false
      if model.hasOpenAIKey {
        key = ""
        dismiss()
      }
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Label(disclosure.title, systemImage: "waveform.badge.exclamationmark")
            .font(.headline)
          ForEach(disclosure.facts, id: \.title) { fact in
            VStack(alignment: .leading, spacing: Spacing.xs) {
              Text(fact.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
              Text(fact.text)
            }
            .accessibilityElement(children: .combine)
          }
        }
        if model.hasOpenAIKey {
          Section {
            Label("Your OpenAI key is saved on this iPhone.", systemImage: "key.fill")
            Button("Remove Key", role: .destructive) { model.removeKey() }
          }
        } else {
          Section {
            SecureField("OpenAI API key", text: $key)
              .textContentType(.password)
              .autocorrectionDisabled()
              .textInputAutocapitalization(.never)
          } footer: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
              Text(
                "With a key, OpenAI transcribes your Recordings, writes Notes when this iPhone can't, and runs whatever you set to OpenAI in Transcription and Writing."
              )
              Text("Create a key at platform.openai.com. You can remove it here at any time.")
            }
          }
        }
        if let problem = model.problem {
          Section { ProblemLabel(problem) }
        }
      }
      .sheetTitle(Text("OpenAI"))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
        if !model.hasOpenAIKey {
          ToolbarItem(placement: .confirmationAction) {
            Button("Agree and Save Key", systemImage: "checkmark", role: .confirm, action: save)
              .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
          }
        }
      }
    }
  }
}
