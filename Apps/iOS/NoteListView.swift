import NoteKit
import SwiftData
import SwiftUI

/// Every Note, newest first, with its title and status.
struct NoteListView: View {
  @Query(sort: \Note.createdAt, order: .reverse) private var notes: [Note]
  @State private var player = RecordingPlayer()
  #if DEBUG
    @Environment(\.modelContext) private var modelContext
  #endif

  var body: some View {
    NavigationStack {
      List(notes) { note in
        HStack {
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
          Spacer()
          if note.recording != nil {
            let isPlaying = player.playingNoteID == note.id
            Button(
              isPlaying ? "Stop" : "Play Recording",
              systemImage: isPlaying ? "stop.circle.fill" : "play.circle.fill"
            ) {
              player.toggle(note)
            }
            .labelStyle(.iconOnly)
            .font(.title)
            .buttonStyle(.borderless)
          }
        }
      }
      .safeAreaInset(edge: .bottom) {
        if let problem = player.problem {
          Text(problem)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding()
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
