import DesignKit
import NoteKit
import SwiftUI

/// The three most recent Notes, under the Record button.
struct RecentNotesView: View {
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    if !notes.recent.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.s) {
        Text("Recent")
          .font(.footnote)
          .foregroundStyle(.secondary)
        ForEach(notes.recent) { note in
          NavigationLink(value: note) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
              Text(
                note.status.title(
                  for: note.status == .ready ? note.title : "", mode: note.mode,
                  recordedAt: note.recordedAt)
              )
              .font(.headline)
              .lineLimit(2)
              .multilineTextAlignment(.leading)
              if let pill = StatusPill(status: note.status) {
                StatusPillLabel(pill)
              } else {
                Text(note.recordedAt, format: .relative(presentation: .named))
                  .font(.footnote)
                  .foregroundStyle(.secondary)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .hiddenInAlwaysOn()
    }
    if let problem = notes.problem {
      ProblemLabel(problem)
        .font(.footnote)
    }
  }
}

/// A Note that is not ready: where it is, and Retry when it failed.
struct NoteStatusView: View {
  let note: WatchNote
  @Environment(WatchNotes.self) private var notes
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    // Scrolls, so the message is never cut and the content starts below the
    // navigation title on every Watch size.
    ScrollView {
      VStack(spacing: Spacing.s) {
        content
      }
    }
    .navigationTitle("Note")
  }

  @ViewBuilder private var content: some View {
    if let pill = StatusPill(status: note.status) {
      Image(systemName: pill.systemImage)
        .font(.title2)
        .foregroundStyle(pill.tone.style)
        .accessibilityHidden(true)
    }
    Text(note.status.wearerLabel())
      .font(.headline)
    Text(note.recordedAt, format: .dateTime.weekday().hour().minute())
      .font(.footnote)
      .foregroundStyle(.secondary)
    if note.status == .failed {
      Text("The Recording is safe on your iPhone.")
        .font(.footnote)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      Button("Retry", systemImage: "arrow.clockwise") {
        notes.retry(note)
        dismiss()
      }
      .buttonStyle(.glass)
    }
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
    /// The page's first kind, which gives its glyph and colour.
    let kind: ItemKind
    /// Each Item with its position in the Note.
    let items: [(index: Int, item: ItemContent)]
  }

  private var pages: [Page] {
    let groups: [(String, [ItemKind])] = [
      (ItemKind.commitment.heading(), [.commitment]),
      (ItemKind.ask.heading(), [.ask]),
      (ItemKind.followUp.heading(), [.followUp]),
      (String(localized: "Decisions & Key Points"), [.decision, .keyPoint]),
      (String(localized: "Terms & Review"), [.term, .reviewQuestion]),
    ]
    return groups.compactMap { heading, kinds in
      let items = note.items.enumerated()
        .filter { kinds.contains($0.element.kind) }
        .map { (index: $0.offset, item: $0.element) }
      return items.isEmpty
        ? nil : Page(id: kinds[0].rawValue, heading: heading, kind: kinds[0], items: items)
    }
  }

  var body: some View {
    TabView {
      if !note.flaggedMarks.isEmpty {
        FlaggedPage(note: note)
      }
      ForEach(pages) { page in
        ScrollView {
          VStack(alignment: .leading, spacing: Spacing.s) {
            KindHeader(Text(page.heading), systemImage: page.kind.systemImage, tint: page.kind.tint)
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
    .navigationTitle(note.title.isEmpty ? String(localized: "Note") : note.title)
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
  @Environment(\.motionPolicy) private var motion
  @State private var isExpanded = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Button {
        withAnimation(motion.animation(.reveal)) { isExpanded.toggle() }
      } label: {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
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
      .accessibilityHint(
        isExpanded ? Text("Shows the short text") : Text("Shows the full sentence"))
      if isExpanded, let clip = notes.evidenceClip(noteID: noteID, item: index) {
        EvidencePlayControl(clip: clip, startMilliseconds: item.evidence.timestampMilliseconds)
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
      VStack(alignment: .leading, spacing: Spacing.s) {
        KindHeader(Text("Flagged"), systemImage: "flag.fill", tint: Palette.accent)
        ForEach(Array(note.flaggedMarks.enumerated()), id: \.offset) { position, flag in
          VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(flag.summary)
              .fixedSize(horizontal: false, vertical: true)
            if let clip = notes.evidenceClip(
              noteID: note.noteID,
              item: FlaggedMark.evidenceIndex(at: position, itemCount: note.items.count))
            {
              EvidencePlayControl(clip: clip, startMilliseconds: flag.markMilliseconds)
            } else {
              Text(
                Duration.milliseconds(flag.markMilliseconds)
                  .formatted(.time(pattern: .minuteSecond))
              )
              .font(Typography.liveNumerals(.footnote))
              .foregroundStyle(.secondary)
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
  let startMilliseconds: Int
  @Environment(EvidencePlayer.self) private var player
  @Environment(RecordingModel.self) private var recording

  var body: some View {
    EvidenceButton(startMilliseconds: startMilliseconds, isPlaying: player.playing == clip) {
      Task { await player.toggle(clip, isRecordingOpen: recording.screen.isRecordingOpen) }
    }
    if let problem = player.problem {
      ProblemLabel(problem)
        .font(.footnote)
    }
  }
}

private struct SummaryPage: View {
  let note: WatchNote

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.s) {
        Label(
          note.mode.wearerName() ?? String(localized: "Summary"), systemImage: note.mode.systemImage
        )
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Palette.accent)
        Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
          .font(.title3.bold())
          .accessibilityAddTraits(.isHeader)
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
    // A scroll view like the other pages, so the heading starts below the
    // navigation title instead of under it.
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.s) {
        Text("Actions")
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
        if note.items.contains(where: { $0.kind == .commitment }) {
          RemindersAction(noteID: note.noteID)
        }
        AskButton(noteID: note.noteID)
        Button("Delete Note", systemImage: "trash", role: .destructive) {
          isConfirming = true
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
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
      Label("Added to Reminders", systemImage: "checkmark.circle.fill")
        .font(.footnote)
    case .nothingToAdd:
      Label("Nothing to add to Reminders", systemImage: "checklist")
        .font(.footnote)
    case .failed:
      VStack(alignment: .leading, spacing: Spacing.xs) {
        ProblemLabel(
          LocalizedStringResource("Couldn't add to Reminders. Check WristNote on your iPhone.")
        )
        .font(.footnote)
        addButton(LocalizedStringKey("Try Again"))
      }
    case nil:
      addButton(LocalizedStringKey("Add to Reminders"))
    }
  }

  private func addButton(_ title: LocalizedStringKey) -> some View {
    Button(title, systemImage: "checklist") {
      notes.askForDelivery(noteID: noteID, to: .reminders)
    }
  }
}
