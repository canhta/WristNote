import NoteKit
import SwiftData
import SwiftUI

/// Who the Wearer is and what words to listen for: name, role, vocabulary,
/// and the terms learned from corrections in transcripts.
struct ProfileSettingsView: View {
  @Environment(ProfileSettings.self) private var settings
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \LearnedTerm.learnedAt, order: .reverse) private var learned: [LearnedTerm]
  @State private var newTerm = ""

  var body: some View {
    @Bindable var settings = settings
    NavigationStack {
      Form {
        Section {
          TextField("Name", text: $settings.profile.name)
            .textContentType(.name)
          TextField("Role", text: $settings.profile.role)
        } header: {
          Text("About You")
        } footer: {
          Text("Notes are written from your point of view. Your name helps tell what you promised.")
        }
        Section {
          Picker("Note Language", selection: $settings.profile.noteLanguage) {
            ForEach(NoteLanguage.allCases, id: \.self) { Text($0.pickerName) }
          }
        } footer: {
          Text(
            "Automatic writes each Note in the language you mostly spoke in that Recording. Choose a language to always get Notes in it."
          )
        }
        Section {
          ForEach([Mode.memo, .meeting, .lecture], id: \.self) { mode in
            Picker(
              selection: Binding(
                get: { templates.modeDefault(for: mode) },
                set: { templates.setDefault($0, for: mode) })
            ) {
              ForEach(templates.all) { Text($0.name).tag($0.id) }
            } label: {
              Text(template: "Default for \(mode.templateName)")
            }
          }
          NavigationLink {
            TemplateLibraryView()
          } label: {
            Label {
              Text(template: "Template Library")
            } icon: {
              Image(systemName: "doc.text")
            }
          }
        } header: {
          Text(template: "Templates")
        } footer: {
          Text(
            template:
              "A Template shapes how a Note is written: its sections and what it focuses on. These are used for Notes you record from now on, unless a Series, a Rule or your choice for one Note says otherwise."
          )
        }
        Section {
          ForEach(settings.profile.vocabulary, id: \.self) { Text($0) }
            .onDelete { settings.profile.vocabulary.remove(atOffsets: $0) }
          TextField("Add a Name or Term", text: $newTerm)
            .onSubmit(addTerm)
            .submitLabel(.done)
        } header: {
          Text("Vocabulary")
        } footer: {
          Text(
            "Names, products and jargon to listen for. Up to 50 terms go with each Recording: your name, the people in the meeting, this list, then what you corrected."
          )
        }
        if !learned.isEmpty {
          Section {
            ForEach(learned) { Text($0.text) }
              .onDelete { offsets in
                for offset in offsets { modelContext.delete(learned[offset]) }
              }
          } header: {
            Text("Learned From Corrections")
          } footer: {
            Text("Correct a word in a Note's transcript and it is added here.")
          }
        }
      }
      .navigationTitle("Profile")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
  }

  private func addTerm() {
    settings.addVocabularyTerm(newTerm)
    newTerm = ""
  }
}

extension NoteLanguage {
  fileprivate var pickerName: LocalizedStringKey {
    switch self {
    case .automatic: "Automatic"
    case .english: "English"
    case .vietnamese: "Tiếng Việt"
    }
  }
}
