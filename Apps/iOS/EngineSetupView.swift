import DesignKit
import EngineKit
import SwiftUI

/// The OpenAI Engine's setup: what happens to the Wearer's audio, then their
/// key, which opts into OpenAI even where Apple Intelligence could make the
/// Notes. Accepting and saving are one action, so no audio
/// leaves the iPhone before the disclosure is accepted.
struct EngineSetupView: View {
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var isSaving = false

  private let disclosure = OpenAIDisclosure.current()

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
          } footer: {
            if model.isAppleIntelligenceAvailable {
              Text("Remove the key to go back to Apple Intelligence.")
            }
          }
        } else {
          Section {
            SecureField("OpenAI API key", text: $key)
              .textContentType(.password)
              .autocorrectionDisabled()
              .textInputAutocapitalization(.never)
            Button("Agree and Save Key") {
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
            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
          } footer: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
              if model.isAppleIntelligenceAvailable {
                Text(
                  "Apple Intelligence makes your Notes on this iPhone now. With a key, OpenAI makes them instead."
                )
              }
              Text("Create a key at platform.openai.com. You can remove it here at any time.")
            }
          }
        }
        if let problem = model.problem {
          Section { ProblemLabel(problem) }
        }
      }
      .navigationTitle("OpenAI")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
  }
}
