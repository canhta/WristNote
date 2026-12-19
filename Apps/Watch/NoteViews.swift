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
          // On the leading line of the rows' text, inside their buttons.
          .padding(.leading, Spacing.xs + Spacing.xxs)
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
              if let status = StatusIndicator(status: note.status) {
                StatusLabel(status)
                  .font(.footnote.weight(.semibold))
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
    if let status = StatusIndicator(status: note.status) {
      Image(systemName: status.systemImage)
        .font(.title2)
        .foregroundStyle(status.tone.style)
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

/// One Note as vertical pages the Crown turns, in the iPhone's order: the
/// summary (meta line, title, one-liner), then one page per kind the Wearer
/// acts on, Commitments first, then the Flagged Marks, then the rest, then
/// actions. Pages with nothing on them are left out.
struct NoteDetailView: View {
  let note: WatchNote
  @Environment(EvidencePlayer.self) private var player
  @Environment(DoubleTapPreferences.self) private var preferences
  @State private var shown = PageID.summary

  /// Which page the Crown has turned to.
  private enum PageID: Hashable {
    case summary
    case kind(ItemKind)
    case flagged
    case actions
  }

  private struct Page: Identifiable {
    let kind: ItemKind
    /// Each Item with its position in the Note.
    let items: [(index: Int, item: ItemContent)]
    var id: ItemKind { kind }
  }

  private func pages(of kinds: [ItemKind]) -> [Page] {
    kinds.compactMap { kind in
      let items = note.items.enumerated()
        .filter { $0.element.kind == kind }
        .map { (index: $0.offset, item: $0.element) }
      return items.isEmpty ? nil : Page(kind: kind, items: items)
    }
  }

  var body: some View {
    TabView(selection: $shown) {
      SummaryPage(note: note)
        .tag(PageID.summary)
      ForEach(pages(of: ItemKind.actionable)) { page in
        kindPage(page)
          .tag(PageID.kind(page.kind))
      }
      if !note.flaggedMarks.isEmpty {
        FlaggedPage(note: note)
          .tag(PageID.flagged)
      }
      ForEach(pages(of: ItemKind.reference)) { page in
        kindPage(page)
          .tag(PageID.kind(page.kind))
      }
      ActionsPage(note: note)
        .tag(PageID.actions)
    }
    .tabViewStyle(.verticalPage)
    #if DEBUG
      .task { if FixtureNotes.showsCommitments { shown = .kind(.commitment) } }
    #endif
    .hiddenInAlwaysOn()
    .scrollInputBehavior(
      preferences.settings.noteDetail == .nextPage ? .enabled : .disabled,
      for: .handGestureShortcut
    )
    .onDisappear { player.stop() }
  }

  private func kindPage(_ page: Page) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.m) {
        KindHeader(
          Text(page.kind.heading()), systemImage: page.kind.systemImage, tint: page.kind.tint)
        ForEach(page.items, id: \.index) { entry in
          WristItemView(item: entry.item, noteID: note.noteID, index: entry.index)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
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
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
          // A to-do shows whether the Wearer ticked it off on the iPhone.
          if item.kind.isToDo {
            Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
              .foregroundStyle(item.isDone ? item.kind.tint : AnyShapeStyle(.secondary))
              .accessibilityLabel(item.isDone ? Text("Done") : Text("Not Done"))
          }
          VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(isExpanded || item.wristText.isEmpty ? item.text : item.wristText)
              .multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)
              .foregroundStyle(item.isDone ? .secondary : .primary)
            if isExpanded, let due = item.due {
              Text(
                due,
                format: item.dueHasTime
                  ? .dateTime.weekday().day().month().hour().minute()
                  : .dateTime.weekday().day().month()
              )
              .font(.footnote)
              .foregroundStyle(.secondary)
            }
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
        KindHeader(Text("Flagged"), systemImage: "flag.fill", tint: .secondary)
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

/// The first page: the meta line, the title and the one-liner, readable at a
/// glance.
private struct SummaryPage: View {
  let note: WatchNote
  @ScaledMetric(relativeTo: .footnote) private var glyphWidth: CGFloat = 18

  /// The Mode and when it was recorded. Partial is a line of its own, so a
  /// wrapped line never starts with a separator on the narrow screen.
  private var facts: String {
    var parts: [String] = []
    if let mode = note.mode.wearerName() { parts.append(mode) }
    parts.append(note.recordedAt.formatted(.dateTime.weekday().hour().minute()))
    return parts.joined(separator: " · ")
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.s) {
        Label {
          Text(facts)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: note.mode.systemImage)
        }
        .labelStyle(TightLabelStyle(glyphWidth: glyphWidth))
        .font(.footnote)
        .foregroundStyle(.secondary)
        if note.isPartial {
          Label("Partial", systemImage: "scissors")
            .labelStyle(TightLabelStyle(glyphWidth: glyphWidth))
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
          .font(.title3.bold())
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        if !note.oneLiner.isEmpty {
          Text(note.oneLiner)
            .fixedSize(horizontal: false, vertical: true)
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
        if note.items.contains(where: \.kind.isToDo) {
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
