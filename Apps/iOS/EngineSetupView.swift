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
    NavigationStack { OpenAIKeySettingsView(isReplacing: isReplacing, isSheet: true) }
  }
}

/// The OpenAI Engine's setup: what happens to the Wearer's audio, then their
/// key, which runs the stages set to OpenAI, and under Automatic transcribes
/// and writes when Apple can't (ADR-0004). Accepting and saving are one action,
/// so no audio leaves the iPhone before the disclosure is accepted. With a key
/// saved, its status leads, then Replace Key and Remove Key, then the
/// disclosure; Replace Key keeps the status and puts the field in the
/// actions' place, with Cancel. Saving closes at once (the Notes that waited
/// are made by the app meanwhile); a key that is not saved stays on the page
/// with the reason under the field. A key saved under an older disclosure
/// keeps its status under the changed disclosure, which leads and names the
/// page, with Agree only, as an update to terms is agreed to: OpenAI shows a
/// key once, so it is not asked for again.
struct OpenAIKeySettingsView: View {
  @Environment(EngineSetup.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var isSaving = false
  /// Whether the field shows over a saved key: Replace Key.
  @State private var isReplacing: Bool
  @State private var isConfirmingRemove = false
  @FocusState private var isKeyFocused: Bool
  /// Shown on its own as a sheet, with the close button, rather than pushed
  /// from Settings.
  private let isSheet: Bool

  private let disclosure = OpenAIDisclosure.current()

  init(isReplacing: Bool = false, isSheet: Bool = false) {
    _isReplacing = State(initialValue: isReplacing)
    self.isSheet = isSheet
  }

  /// "Get a key from OpenAI.", OpenAI an underlined link to its keys page:
  /// a name, not an address that wraps mid-word at large sizes.
  private static var createKeyFooter: AttributedString {
    var text = AttributedString(
      localized: "Get a key from [OpenAI](https://platform.openai.com/api-keys).")
    for run in text.runs where run.link != nil {
      text[run.range].underlineStyle = .single
    }
    return text
  }

  /// What scrolls into view so the field and its footer (a refusal) stay
  /// above the keyboard.
  private enum Anchor: Hashable { case keyField }

  private var isEnteringKey: Bool { !model.hasOpenAIKey || isReplacing }

  private var problem: Text? {
    if let block = model.block, block == .openAIKeyUnreadable { return Text(block.reason()) }
    return model.problem.map { Text($0.words) }
  }

  /// The saved key waits for the Wearer to agree to the changed disclosure.
  private var isAgreeing: Bool { model.needsAgreement && !isReplacing }

  /// Replacing a saved key: the status stays, Cancel goes back to it.
  private var isReplacingSavedKey: Bool { model.hasOpenAIKey && isReplacing }

  /// Accepts the disclosure and saves the key in one action, and closes at
  /// once when it is saved.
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

  /// Agrees to the changed disclosure for the saved key, and closes at once
  /// (the Notes that waited are made by the app meanwhile).
  private func agree() {
    if model.agree() { dismiss() }
  }

  private func cancelReplacing() {
    key = ""
    isReplacing = false
    isKeyFocused = false
    model.clearProblem()
  }

  var body: some View {
    ScrollViewReader { proxy in
      Form {
        if isAgreeing {
          disclosureSection
        }
        if model.hasOpenAIKey {
          Section { KeySavedLabel() }
        }
        if isReplacingSavedKey {
          keyField
          disclosureSection
        } else if isAgreeing {
          actions
        } else if isEnteringKey {
          // The first key: what happens to the audio is read before it is
          // agreed to with the key.
          disclosureSection
          keyField
        } else {
          actions
          disclosureSection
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
    .sheetTitle(isAgreeing ? Text("What’s Sent to OpenAI") : Text("OpenAI Key"))
    // Cancel takes Back's place while a saved key is being replaced.
    .navigationBarBackButtonHidden(isReplacingSavedKey)
    .toolbar {
      if isReplacingSavedKey {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", action: cancelReplacing)
        }
      } else if isSheet {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
      if isAgreeing {
        ToolbarItem(placement: .confirmationAction) {
          Button("Agree", action: agree)
        }
      } else if isEnteringKey {
        // Words, not a bare checkmark: saving also agrees to the disclosure,
        // so the button says so.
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

  /// What happens to the Wearer's audio with their key.
  private var disclosureSection: some View {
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
    } header: {
      if isAgreeing {
        Text("This has changed since you last agreed.")
          .textCase(nil)
      }
    }
  }

  private var keyField: some View {
    Section {
      SecureField("OpenAI Key", text: $key)
        .focused($isKeyFocused)
        .textContentType(.password)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .onSubmit(save)
        .id(Anchor.keyField)
    } footer: {
      // Why the last key was not saved, then where keys are made, one tap
      // away: the link underlined so it reads as one in the label colour.
      VStack(alignment: .leading, spacing: Spacing.s) {
        if let problem {
          ProblemLabel(problem)
        }
        Text(Self.createKeyFooter)
      }
    }
  }

  /// Actions in a list are whole rows led by their glyph, as in Settings;
  /// Remove in the system red, asked first.
  private var actions: some View {
    Section {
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

  /// Brings the field to the middle of what the keyboard leaves, its footer
  /// under it, once the keyboard has risen.
  private func scroll(_ proxy: ScrollViewProxy) {
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      withAnimation { proxy.scrollTo(Anchor.keyField, anchor: .center) }
    }
  }
}

/// That a key is saved, with the system's green check: on the key's page and
/// in onboarding.
struct KeySavedLabel: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    // A list's own label wraps under its glyph at accessibility sizes.
    if dynamicTypeSize.isAccessibilitySize {
      label.labelStyle(.tight)
    } else {
      label
    }
  }

  private var label: some View {
    Label {
      Text("Your key is saved on this iPhone.")
    } icon: {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(.green)
    }
  }
}

extension EngineSetup.Problem {
  /// Why the key or the agreement was not saved, or the key not removed.
  fileprivate var words: LocalizedStringResource {
    switch self {
    case .keyMissing: "Paste your OpenAI key."
    case .keyRefused: "OpenAI refused this key."
    case .keyNotSaved: "Couldn’t save the key."
    case .agreementNotSaved: "Couldn’t save your agreement."
    case .keyNotRemoved: "Couldn’t remove the key."
    }
  }
}
