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
              Text(note.status == .ready ? note.displayTitle : note.status.wristLabel)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
              HStack(spacing: 4) {
                if note.status != .ready { Text("Note ·") }
                Text(note.recordedAt, format: .relative(presentation: .named))
              }
              .font(.footnote)
              .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .hiddenInAlwaysOn()
    }
    if let problem = notes.problem {
      Text(problem)
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }
}

extension WatchNote {
  fileprivate var displayTitle: String { title.isEmpty ? "Untitled Note" : title }
}

extension NoteStatus {
  /// What the Wearer reads on the wrist for a Note that is not ready yet.
  fileprivate var wristLabel: String {
    switch self {
    case .recording: "Recording"
    case .syncing: "Syncing"
    case .queued: "Waiting to process"
    case .processing: "Processing"
    case .ready: "Ready"
    case .failed: "Failed"
    }
  }
}

/// A Note that is not ready: where it is, and Retry when it failed.
struct NoteStatusView: View {
  let note: WatchNote
  @Environment(WatchNotes.self) private var notes
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 8) {
      Text(note.status.wristLabel)
        .font(.headline)
      Text(note.recordedAt, format: .dateTime.weekday().hour().minute())
        .font(.footnote)
        .foregroundStyle(.secondary)
      if note.status == .failed {
        Text("The Recording is safe on your iPhone.")
          .font(.footnote)
          .multilineTextAlignment(.center)
        Button("Retry", systemImage: "arrow.clockwise") {
          notes.retry(note)
          dismiss()
        }
      }
    }
    .navigationTitle("Note")
  }
}

/// One Note as vertical pages: the Wearer's flagged Marks, Commitments, Asks,
/// Follow-ups, decisions and key points, a lecture's terms and review
/// questions, the summary, then actions. Pages with nothing on them are left
/// out.
struct NoteDetailView: View {
  let note: WatchNote
  @Environment(EvidencePlayer.self) private var player
  @Environment(DoubleTapPreferences.self) private var preferences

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
      if !note.flaggedMarks.isEmpty {
        FlaggedPage(note: note)
      }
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
    .hiddenInAlwaysOn()
    .scrollInputBehavior(
      preferences.settings.noteDetail == .nextPage ? .enabled : .disabled,
      for: .handGestureShortcut
    )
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
        EvidencePlayControl(clip: clip)
      }
    }
  }
}

/// The Wearer's flagged Marks: what was said around each, with a control that
/// replays its Evidence while the iPhone still has the audio.
private struct FlaggedPage: View {
  let note: WatchNote
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        Text("Flagged")
          .font(.headline)
          .foregroundStyle(.tint)
        ForEach(Array(note.flaggedMarks.enumerated()), id: \.offset) { position, flag in
          VStack(alignment: .leading, spacing: 4) {
            Text(flag.summary)
              .fixedSize(horizontal: false, vertical: true)
            Text(
              Duration.milliseconds(flag.markMilliseconds)
                .formatted(.time(pattern: .minuteSecond))
            )
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
            if let clip = notes.evidenceClip(
              noteID: note.noteID,
              item: FlaggedMark.evidenceIndex(at: position, itemCount: note.items.count))
            {
              EvidencePlayControl(clip: clip)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

/// Plays or stops one Evidence clip, and says when it cannot play.
private struct EvidencePlayControl: View {
  let clip: URL
  @Environment(EvidencePlayer.self) private var player
  @Environment(RecordingModel.self) private var recording

  var body: some View {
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

private struct SummaryPage: View {
  let note: WatchNote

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
        if note.isPartial {
          Label("Partial: the Recording was cut short.", systemImage: "scissors")
            .font(.footnote)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct ActionsPage: View {
  let note: WatchNote
  @Environment(WatchNotes.self) private var notes
  @Environment(\.dismiss) private var dismiss
  @State private var isConfirming = false

  var body: some View {
    VStack(spacing: 8) {
      Text("Actions")
        .font(.headline)
        .foregroundStyle(.tint)
      if note.items.contains(where: { $0.kind == .commitment }) {
        RemindersAction(noteID: note.noteID)
      }
      AskButton(noteID: note.noteID)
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

private struct RemindersAction: View {
  let noteID: UUID
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    switch notes.deliveryState(noteID: noteID, destination: .reminders) {
    case .asked:
      Label("Your iPhone adds them", systemImage: "iphone")
        .font(.footnote)
    case .added:
      Label("Added to Reminders", systemImage: "checkmark.circle")
        .font(.footnote)
    case .nothingToAdd:
      Label("Nothing to add to Reminders", systemImage: "checklist")
        .font(.footnote)
    case .failed:
      VStack(spacing: 4) {
        Label(
          "Couldn't add to Reminders. Check WristNote on your iPhone.",
          systemImage: "exclamationmark.triangle"
        )
        .font(.footnote)
        addButton("Try Again")
      }
    case nil:
      addButton("Add to Reminders")
    }
  }

  private func addButton(_ title: LocalizedStringKey) -> some View {
    Button(title, systemImage: "checklist") {
      notes.askForDelivery(noteID: noteID, to: .reminders)
    }
  }
}
