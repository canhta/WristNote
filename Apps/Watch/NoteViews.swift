import DestinationKit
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
    }
    if let problem = notes.problem {
      Text(problem)
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }
}

extension NoteSummary {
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
  let note: NoteSummary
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

/// One Note as vertical pages: Commitments, Asks, Follow-ups, decisions and
/// key points, the summary, then actions. Pages with nothing on them are left
/// out.
struct NoteDetailView: View {
  let note: NoteSummary
  @Environment(DoubleTapPreferences.self) private var preferences

  private struct Page: Identifiable {
    let id: String
    let heading: String
    let items: [ItemContent]
  }

  private var pages: [Page] {
    let groups: [(String, [ItemKind])] = [
      ("Commitments", [.commitment]),
      ("Asks", [.ask]),
      ("Follow-ups", [.followUp]),
      ("Decisions & Key Points", [.decision, .keyPoint]),
    ]
    return groups.compactMap { heading, kinds in
      let items = note.items.filter { kinds.contains($0.kind) }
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
            ForEach(Array(page.items.enumerated()), id: \.offset) { _, item in
              WristItemView(item: item)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      SummaryPage(note: note)
      ActionsPage(note: note)
    }
    .tabViewStyle(.verticalPage)
    .scrollInputBehavior(
      preferences.settings.noteDetail == .nextPage ? .enabled : .disabled,
      for: .handGestureShortcut
    )
    .navigationTitle(note.title.isEmpty ? "Note" : note.title)
  }
}

/// An Item's wrist text; a tap shows its full sentence.
private struct WristItemView: View {
  let item: ItemContent
  @State private var isExpanded = false

  var body: some View {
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
  let note: NoteSummary
  @Environment(WatchNotes.self) private var notes
  @Environment(RecordingModel.self) private var recording
  @Environment(\.dismiss) private var dismiss
  @State private var isConfirming = false
  @State private var askedForReminders = false

  var body: some View {
    VStack(spacing: 8) {
      Text("Actions")
        .font(.headline)
        .foregroundStyle(.tint)
      if note.items.contains(where: { $0.kind == .commitment }) {
        if askedForReminders {
          Label("Your iPhone adds them", systemImage: "checkmark.circle")
            .font(.footnote)
        } else {
          Button("Add to Reminders", systemImage: "checklist") {
            recording.requestDelivery(
              noteID: note.noteID, destination: DestinationID.reminders.rawValue)
            askedForReminders = true
          }
        }
      }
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
