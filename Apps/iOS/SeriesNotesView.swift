import NoteKit
import SwiftUI

/// The Notes of one Series, newest first, narrowed by what the Wearer searched.
struct SeriesNotesView: View {
  let series: Series
  let search: NoteSearch
  let player: RecordingPlayer

  var body: some View {
    List(search.results(from: series.orderedNotes)) { note in
      NoteRow(note: note, player: player)
    }
    .navigationTitle(series.title.isEmpty ? "Untitled event" : series.title)
    .navigationBarTitleDisplayMode(.inline)
  }
}
