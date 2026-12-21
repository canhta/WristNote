import DesignKit
import NoteKit
import SwiftData
import SwiftUI

/// The Notes of one Series, newest first, narrowed by what the Wearer searched,
/// under the Template the Series' Notes are written with.
struct SeriesNotesView: View {
  let series: Series
  let search: NoteSearch
  let player: RecordingPlayer
  @State private var actions = NoteActions()
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.modelContext) private var modelContext

  var body: some View {
    List {
      Section {
        Picker(
          selection: Binding(
            get: { series.defaultTemplate.flatMap { templates.template($0) }?.id },
            set: { choose($0) })
        ) {
          Text(template: "None").tag(TemplateID?.none)
          ForEach(templates.all) { Text($0.name).tag(Optional($0.id)) }
        } label: {
          Label {
            Text(template: "Template")
          } icon: {
            Image(systemName: "doc.text")
          }
        }
        .tint(.secondary)
      } footer: {
        Text(
          template:
            "Used for new Notes in this Series. With None, your Rules and Mode defaults apply."
        )
      }
      Section {
        ForEach(search.results(from: series.orderedNotes)) { note in
          NoteRow(note: note, player: player, actions: actions, showsDate: true)
        }
      }
    }
    .noteActions(actions)
    // A deleted Note's audio stops with it.
    .task { actions.onDelete = { [player] in player.stop(ifPlayingAnyOf: $0) } }
    .navigationTitle(eventTitle(series.title))
    .navigationBarTitleDisplayMode(.inline)
  }

  private func choose(_ id: TemplateID?) {
    series.defaultTemplate = id
    try? modelContext.save()
  }
}
