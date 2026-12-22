import DesignKit
import EngineKit
import SwiftUI

/// The OpenAI key's page on its own, as a sheet: from the Notes screen and
/// onboarding, and from a Note whose key OpenAI refused, which opens on the
/// field for a new key.
struct EngineSetupView: View {
  /// Opens on the field, ready to type, even over a saved key.
  var isReplacing = false

  var body: some View {
    SettingsSheet { OpenAIKeySettingsView(isReplacing: isReplacing) }
  }
}

/// The OpenAI Engine's setup: what happens to the Wearer's audio, then their
/// key, which runs the stages set to OpenAI, and under Automatic transcribes
/// and writes when Apple can't (ADR-0004). Accepting and saving are one action,
/// so no audio leaves the iPhone before the disclosure is accepted. Pushed from
/// Settings; saving goes back, and a key that is not saved stays on the page
/// with the reason under the field.
struct OpenAIKeySettingsView: View {
  @Environment(EngineSetupModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var isSaving = false
  /// Whether the field shows over a saved key: Replace Key.
  @State private var isReplacing: Bool
  @State private var isConfirmingRemove = false
  @FocusState private var isKeyFocused: Bool

  private let disclosure = OpenAIDisclosure.current()

  init(isReplacing: Bool = false) {
    _isReplacing = State(initialValue: isReplacing)
  }

  /// "Create a key at platform.openai.com.", the address an underlined link.
  private static var createKeyFooter: AttributedString {
    var text = AttributedString(
      localized: "Create a key at [platform.openai.com](https://platform.openai.com/api-keys).")
    for run in text.runs where run.link != nil {
      text[run.range].underlineStyle = .single
    }
    return text
  }

  /// What scrolls into view so the field and its footer (a refusal) stay
  /// above the keyboard.
  private enum Anchor: Hashable { case keyField }

  private var isEnteringKey: Bool { !model.hasOpenAIKey || isReplacing }

  private var problem: LocalizedStringResource? {
    model.cannotReadKey ? model.setupProblem : model.problem
  }

  /// Accepts the disclosure and saves the key in one action; closes only
  /// once the key is saved.
  private func save() {
    Task {
      isSaving = true
      let saved = await model.accept(key: key)
      isSaving = false
      if saved {
        key = ""
        isReplacing = false
        dismiss()
      }
    }
  }

  var body: some View {
    ScrollViewReader { proxy in
      Form {
        if !isEnteringKey {
          Section {
            Label {
              Text("Your key is saved on this iPhone.")
            } icon: {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            }
          }
        }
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
        if isEnteringKey {
          Section {
            SecureField("OpenAI Key", text: $key)
              .focused($isKeyFocused)
              .textContentType(.password)
              .autocorrectionDisabled()
              .textInputAutocapitalization(.never)
              .onSubmit(save)
              .id(Anchor.keyField)
          } footer: {
            // Why the last key was not saved, then the page that makes keys,
            // one tap away: the address is the link, underlined so it reads
            // as one in the label colour.
            VStack(alignment: .leading, spacing: Spacing.s) {
              if let problem {
                ProblemLabel(problem)
              }
              Text(Self.createKeyFooter)
            }
          }
        } else {
          Section {
            // Actions in a list are whole rows led by their glyph, as in
            // Settings; Remove in the system red, asked first.
            Button("Replace Key", systemImage: "arrow.triangle.2.circlepath") {
              isReplacing = true
            }
            Button("Remove Key", systemImage: "trash", role: .destructive) {
              isConfirmingRemove = true
            }
            .confirmationDialog(
              "Remove your OpenAI key?", isPresented: $isConfirmingRemove,
              titleVisibility: .visible
            ) {
              Button("Remove Key", role: .destructive) { model.removeKey() }
            } message: {
              Text("Recordings that need OpenAI wait until you add a key again.")
            }
          } footer: {
            if let problem {
              ProblemLabel(problem)
            }
          }
        }
      }
      .scrollDismissesKeyboard(.interactively)
      // Opening on the field (no key yet, or Replace Key) goes straight to
      // typing; the field and anything said about it stay above the keyboard.
      .onAppear {
        model.clearProblem()
        if isReplacing { isKeyFocused = true }
      }
      .onChange(of: isReplacing) { _, replacing in
        if replacing { isKeyFocused = true }
      }
      .onChange(of: isKeyFocused) { _, focused in
        if focused { scroll(proxy) }
      }
      .onChange(of: model.problem) { _, problem in
        if problem != nil { scroll(proxy) }
      }
      // A new key, or an emptied field, is not the one that was refused.
      .onChange(of: key) { model.clearProblem() }
    }
    .sheetTitle(Text("OpenAI Key"))
    .toolbar {
      if isEnteringKey {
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

  /// Brings the field to the middle of what the keyboard leaves, its footer
  /// under it, once the keyboard has risen.
  private func scroll(_ proxy: ScrollViewProxy) {
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      withAnimation { proxy.scrollTo(Anchor.keyField, anchor: .center) }
    }
  }
}
