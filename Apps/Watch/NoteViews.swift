import NoteKit
import SwiftUI

/// The three most recent Notes, under the Record button.
struct RecentNotesView: View {
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    if !notes.recent.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Text("Recent")
          .font(.footnote)
          .foregroundStyle(.secondary)
        ForEach(notes.recent) { note in
          NavigationLink(value: note) {
            VStack(alignment: .leading, spacing: 2) {
              Text(note.title.isEmpty ? "Untitled Note" : note.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
              Text(note.recordedAt, format: .relative(presentation: .named))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    }
    if let problem = notes.problem {
      Text(problem)
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }
}

/// One Note as vertical pages: Commitments, Asks, Follow-ups, decisions and
/// key points, a lecture's terms and review questions, the summary, then
/// actions. Pages with nothing on them are left out.
struct NoteDetailView: View {
  let note: NoteSummary
  @Environment(EvidencePlayer.self) private var player

  private struct Page: Identifiable {
    let id: String
    let heading: String
    /// Each Item with its position in the Note.
    let items: [(index: Int, item: ItemContent)]
  }

  private var pages: [Page] {
    let groups: [(String, [ItemKind])] = [
      ("Commitments", [.commitment]),
      ("Asks", [.ask]),
      ("Follow-ups", [.followUp]),
      ("Decisions & Key Points", [.decision, .keyPoint]),
      ("Terms & Review", [.term, .reviewQuestion]),
    ]
    return groups.compactMap { heading, kinds in
      let items = note.items.enumerated()
        .filter { kinds.contains($0.element.kind) }
        .map { (index: $0.offset, item: $0.element) }
      return items.isEmpty ? nil : Page(id: heading, heading: heading, items: items)
    }
  }

  var body: some View {
    TabView {
      ForEach(pages) { page in
        ScrollView {
          VStack(alignment: .leading, spacing: 8) {
            Text(page.heading)
              .font(.headline)
              .foregroundStyle(.tint)
            ForEach(page.items, id: \.index) { entry in
              WristItemView(item: entry.item, noteID: note.noteID, index: entry.index)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      SummaryPage(note: note)
      ActionsPage(note: note)
    }
    .tabViewStyle(.verticalPage)
    .navigationTitle(note.title.isEmpty ? "Note" : note.title)
    .onDisappear { player.stop() }
  }
}

/// An Item's wrist text; a tap shows its full sentence and, while the
/// iPhone still has the audio, a control that replays its Evidence.
private struct WristItemView: View {
  let item: ItemContent
  let noteID: UUID
  let index: Int
  @Environment(WatchNotes.self) private var notes
  @Environment(EvidencePlayer.self) private var player
  @Environment(RecordingModel.self) private var recording
  @State private var isExpanded = false

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Button {
        isExpanded.toggle()
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(isExpanded || item.wristText.isEmpty ? item.text : item.wristText)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
          if isExpanded, let due = item.due {
            Text(due, format: .dateTime.weekday().day().month())
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityHint(isExpanded ? "Shows the short text" : "Shows the full sentence")
      if isExpanded, let clip = notes.evidenceClip(noteID: noteID, item: index) {
        let isPlaying = player.playing == clip
        Button(
          isPlaying ? "Stop" : "Play Evidence",
          systemImage: isPlaying ? "stop.fill" : "play.fill"
        ) {
          Task { await player.toggle(clip, isRecordingOpen: recording.screen.isRecordingOpen) }
        }
        .font(.footnote)
        if let problem = player.problem {
          Text(problem)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
    }
  }
}

private struct SummaryPage: View {
  let note: NoteSummary

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 6) {
        Text("Summary")
          .font(.headline)
          .foregroundStyle(.tint)
        Text(note.title.isEmpty ? "Untitled Note" : note.title)
          .font(.headline)
        if !note.oneLiner.isEmpty {
          Text(note.oneLiner)
        }
        Text(note.recordedAt, format: .dateTime.weekday().hour().minute())
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct ActionsPage: View {
  let note: NoteSummary
  @Environment(WatchNotes.self) private var notes
  @Environment(\.dismiss) private var dismiss
  @State private var isConfirming = false

  var body: some View {
    VStack(spacing: 8) {
      Text("Actions")
        .font(.headline)
        .foregroundStyle(.tint)
      Button("Delete Note", systemImage: "trash", role: .destructive) {
        isConfirming = true
      }
    }
    .confirmationDialog("Delete this Note?", isPresented: $isConfirming) {
      Button("Delete", role: .destructive) {
        notes.delete(note.noteID)
        dismiss()
      }
    } message: {
      Text("It is also deleted on your iPhone, with its Recording.")
    }
  }
}
