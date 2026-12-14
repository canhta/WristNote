import NoteKit
import SwiftData
import SwiftUI

/// Who the Wearer is and what words to listen for: name, role, vocabulary,
/// and the terms learned from corrections in transcripts.
struct ProfileSettingsView: View {
  @Environment(ProfileSettings.self) private var settings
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
