import NoteKit
import SwiftUI

/// The Notes on their way (queued, processing or failed), then the three most
/// recent ready ones, under the Record button.
struct RecentNotesView: View {
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    if !notes.recent.isEmpty || !notes.inFlight.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Text("Recent")
          .font(.footnote)
          .foregroundStyle(.secondary)
        ForEach(notes.inFlight) { update in
          NoteStatusRow(update: update)
        }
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

/// A Note that is not ready: what is happening to it, and whether the Wearer
/// needs to do anything. Recording and syncing show on the record screen.
private struct NoteStatusRow: View {
  let update: NoteStatusUpdate

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Label(update.status.wristTitle, systemImage: update.status.symbol)
        .font(.headline)
        .foregroundStyle(update.status == .failed ? Color.red : Color.primary)
      Text(update.detail)
        .font(.footnote)
      Text(update.recordedAt, format: .relative(presentation: .named))
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

extension NoteStatus {
  fileprivate var wristTitle: String {
    switch self {
    case .recording: "Recording"
    case .syncing: "Sending to iPhone"
    case .queued: "Queued"
    case .processing: "Writing your Note"
    case .ready: "Ready"
    case .failed: "Couldn't make this Note"
    }
  }

  fileprivate var symbol: String {
    switch self {
    case .recording: "mic.fill"
    case .syncing: "arrow.triangle.2.circlepath"
    case .queued: "clock"
    case .processing: "ellipsis"
    case .ready: "checkmark"
    case .failed: "exclamationmark.triangle.fill"
    }
  }
}

extension NoteStatusUpdate {
  fileprivate var detail: String {
    let base =
      switch status {
      case .recording: "Still recording."
      case .syncing: "The audio is on its way."
      case .queued: "Waiting on your iPhone."
      case .processing: "Your iPhone is working on it."
      case .ready: "Ready on your iPhone."
      case .failed: "The audio is safe on your iPhone."
      }
    return isPartial ? base + " Partial: the Recording was cut short." : base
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
