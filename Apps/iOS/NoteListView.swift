import NoteKit
import SwiftData
import SwiftUI

/// Every Note, newest first, with its title and status.
struct NoteListView: View {
  @Query(sort: \Note.createdAt, order: .reverse) private var notes: [Note]
  #if DEBUG
    @Environment(\.modelContext) private var modelContext
  #endif

  var body: some View {
    NavigationStack {
      List(notes) { note in
        VStack(alignment: .leading, spacing: 4) {
          Text(note.title.isEmpty ? "Untitled Note" : note.title)
            .font(.headline)
          HStack(spacing: 6) {
            Text(note.status.label)
            if note.isPartial {
              Text("· Partial")
            }
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
        }
      }
      .overlay {
        if notes.isEmpty {
          ContentUnavailableView("No Notes", systemImage: "applewatch")
        }
      }
      .navigationTitle("Notes")
      #if DEBUG
        .toolbar { FixtureRecordingButton() }
      #endif
    }
    #if DEBUG
      .task {
        guard ProcessInfo.processInfo.arguments.contains(FixtureRecording.launchArgument) else {
          return
        }
        do {
          try await FixtureRecording.run(in: modelContext.container)
        } catch {
          print("Fixture Recording failed: \(error)")
        }
      }
    #endif
  }
}

extension NoteStatus {
  var label: String {
    switch self {
    case .recording: "Recording"
    case .syncing: "Syncing"
    case .queued: "Queued"
    case .processing: "Processing"
    case .ready: "Ready"
    case .failed: "Failed"
    }
  }
}
