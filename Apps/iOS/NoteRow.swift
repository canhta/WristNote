import NoteKit
import SwiftUI

/// One Note in a list: title, one-liner, when and what kind, with Retry for a
/// failed Note and play for one whose audio is still here.
struct NoteRow: View {
  let note: Note
  let player: RecordingPlayer
  @Environment(\.retryNote) private var retryNote

  var body: some View {
    HStack {
      NavigationLink(value: note) {
        VStack(alignment: .leading, spacing: 4) {
          Text(note.title.isEmpty ? "Untitled Note" : note.title)
            .font(.headline)
          if !note.oneLiner.isEmpty {
            Text(note.oneLiner)
              .font(.subheadline)
              .lineLimit(2)
          }
          Text(detail)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }
      if note.status == .failed {
        Button {
          let noteID = note.id
          Task { await retryNote(noteID) }
        } label: {
          IconButtonLabel(title: "Retry", systemImage: "arrow.clockwise")
        }
        .font(.title)
        .buttonStyle(.borderless)
      }
      if note.recording?.hasAudio == true {
        let isPlaying = player.playingNoteID == note.id
        Button {
          player.toggle(note)
        } label: {
          IconButtonLabel(
            title: isPlaying ? "Stop" : "Play Recording",
            systemImage: isPlaying ? "stop.circle.fill" : "play.circle.fill")
        }
        .font(.title)
        .buttonStyle(.borderless)
      }
    }
  }

  /// The time, the Mode once known, the Series, and the status until it is ready.
  private var detail: String {
    var parts = [note.recordedAt.formatted(date: .omitted, time: .shortened)]
    if note.mode != .auto { parts.append(note.mode.label) }
    if let series = note.series, !series.title.isEmpty { parts.append(series.title) }
    if note.status != .ready { parts.append(note.status.label) }
    if note.isPartial { parts.append("Partial") }
    return parts.joined(separator: " · ")
  }
}

/// An icon-only button's label with the HIG's 44 by 44 pt tap area, however
/// small the symbol. The title is what VoiceOver reads.
struct IconButtonLabel: View {
  let title: String
  let systemImage: String

  var body: some View {
    Label(title, systemImage: systemImage)
      .labelStyle(.iconOnly)
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(.rect)
  }
}

extension Mode {
  var label: String {
    switch self {
    case .memo: "Memo"
    case .meeting: "Meeting"
    case .lecture: "Lecture"
    case .auto: "Auto"
    }
  }
}

extension NoteStatus {
  var label: String {
    switch self {
    case .recording: "Recording"
    case .syncing: "Syncing"
    case .queued: "Waiting"
    case .processing: "Processing"
    case .ready: "Ready"
    case .failed: "Failed"
    }
  }
}
