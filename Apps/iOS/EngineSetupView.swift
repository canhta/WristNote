import DesignKit
import EngineKit
import SwiftUI

/// The OpenAI key's page on its own, as a sheet: from the Notes screen and
/// onboarding.
struct EngineSetupView: View {
  var body: some View {
    SettingsSheet { OpenAIKeySettingsView() }
  }
}

/// The OpenAI Engine's setup: what happens to the Wearer's audio, then their
/// key, which runs the stages set to OpenAI, and under Automatic transcribes
/// and writes when Apple can't (ADR-0004). Accepting and saving are one action,
/// so no audio leaves the iPhone before the disclosure is accepted. Pushed from
/// Settings; saving goes back.
struct OpenAIKeySettingsView: View {
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var isSaving = false
  /// Whether the Wearer chose Replace Key: the field shows again over the
  /// saved key.
  @State private var isReplacing = false
  @FocusState private var isKeyFocused: Bool

  private let disclosure = OpenAIDisclosure.current()

  /// "Create a key at platform.openai.com.", the address an underlined link.
  private static var createKeyFooter: AttributedString {
    var text = AttributedString(
      localized: "Create a key at [platform.openai.com](https://platform.openai.com/api-keys).")
    for run in text.runs where run.link != nil {
      text[run.range].underlineStyle = .single
    }
    return text
  }

  /// Accepts the disclosure and saves the key in one action.
  private func save() {
    Task {
      isSaving = true
      await model.accept(key: key)
      isSaving = false
      if model.hasOpenAIKey {
        key = ""
        isReplacing = false
        dismiss()
      }
    }
  }

  var body: some View {
    Form {
      Section {
        Text(disclosure.title)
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
      if model.hasOpenAIKey && !isReplacing {
        Section {
          // Actions in a list are whole rows led by their glyph, as in
          // Settings; Remove in the system red.
          Button("Replace Key", systemImage: "arrow.triangle.2.circlepath") { isReplacing = true }
          Button("Remove Key", systemImage: "trash", role: .destructive) { model.removeKey() }
        } footer: {
          Text("Your key is saved on this iPhone.")
        }
      } else {
        Section {
          SecureField("OpenAI Key", text: $key)
            .focused($isKeyFocused)
            .textContentType(.password)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            // Replace Key goes straight to typing the new one.
            .onAppear { if isReplacing { isKeyFocused = true } }
        } footer: {
          // The page that makes keys, one tap away: the address is the link,
          // underlined so it reads as one in the label colour.
          Text(Self.createKeyFooter)
        }
      }
      if let problem = model.cannotReadKey ? model.setupProblem : model.problem {
        Section { ProblemLabel(problem) }
      }
    }
    .sheetTitle(Text("OpenAI Key"))
    .toolbar {
      if !model.hasOpenAIKey || isReplacing {
        // Words, not a bare checkmark: saving also agrees to the disclosure
        // above, so the button says so.
        ToolbarItem(placement: .confirmationAction) {
          // OpenAI is asked about the key first, a moment at most.
          if isSaving {
            ProgressView()
          } else {
            Button("Agree and Save Key", action: save)
              .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
      }
    }
  }
}
