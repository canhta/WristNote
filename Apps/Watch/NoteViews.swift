import DesignKit
import NoteKit
import SwiftUI
import TransferKit

/// The three most recent Notes, under the record stage: rows on the
/// system's button platter, the title and when it was recorded or where it
/// stands, under a "Recent" heading.
struct RecentNotes: View {
  @Environment(WatchNotes.self) private var notes
  @Environment(\.watchStyle) private var style
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    if !notes.recent.isEmpty || notes.problem != nil {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text("Recent")
          .font(.footnote.weight(.semibold))
          .padding(.horizontal, Spacing.s)
          .accessibilityAddTraits(.isHeader)
        ForEach(notes.recent) { note in
          NavigationLink(value: note) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
              Text(
                note.status.title(
                  for: note.status == .ready ? note.title : "", mode: note.mode,
                  recordedAt: note.recordedAt)
              )
              .font(.system(style.type.rowTitle).weight(.semibold))
              // Two lines in a row; whole at accessibility sizes (DESIGN.md).
              .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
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
            .hiddenInAlwaysOn()
          }
          .buttonBorderShape(.roundedRectangle)
        }
        if let problem = notes.problem {
          ProblemLabel(problem)
            .font(.footnote)
        }
      }
      // A Note arriving or changing state slides in, never pops.
      .animation(motion.animation(.reveal), value: notes.recent)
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
      .scenePadding(.horizontal)
    }
    .navigationTitle("Note")
    .watchBackdrop(note.status == .failed ? .failed : .neutral)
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
      Text("Recording saved on iPhone.")
        .font(.footnote)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      Button {
        notes.retry(note)
        dismiss()
      } label: {
        Label("Retry", systemImage: "arrow.clockwise")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.glass)
    }
  }
}

/// One Note as vertical pages the Crown turns, in the iPhone's order, so a
/// typical Note reads in two or three: the summary (meta line, title,
/// one-liner); what the Wearer acts on, every kind on one page under its
/// header, Commitments first; the Flagged Marks with the rest (Key points,
/// Terms, questions); then actions. Pages with nothing on them are left out.
/// In State wash each page is washed in the colour of the kind it leads with.
struct NoteDetailView: View {
  let note: WatchNote
  @Environment(EvidencePlayer.self) private var player
  @Environment(DoubleTapPreferences.self) private var preferences
  @State private var shown = PageID.summary

  /// Which page the Crown has turned to.
  private enum PageID: Hashable {
    case summary
    /// What the Wearer acts on, Commitments first.
    case toDo
    /// Flagged Marks and the reference kinds.
    case more
    case actions
  }

  /// Items of one kind, each with its position in the Note.
  private struct Group: Identifiable {
    let kind: ItemKind
    let items: [(index: Int, item: ItemContent)]
    var id: ItemKind { kind }
  }

  private func groups(of kinds: [ItemKind]) -> [Group] {
    kinds.compactMap { kind in
      let items = note.items.enumerated()
        .filter { $0.element.kind == kind }
        .map { (index: $0.offset, item: $0.element) }
      return items.isEmpty ? nil : Group(kind: kind, items: items)
    }
  }

  var body: some View {
    let actionable = groups(of: ItemKind.actionable)
    let reference = groups(of: ItemKind.reference)
    TabView(selection: $shown) {
      SummaryPage(note: note)
        .tag(PageID.summary)
        .watchPageBackdrop(.page(nil))
      if !actionable.isEmpty {
        page(actionable, flagged: false)
          .tag(PageID.toDo)
          .watchPageBackdrop(.page(actionable.first?.kind))
      }
      if !note.flaggedMarks.isEmpty || !reference.isEmpty {
        page(reference, flagged: true)
          .tag(PageID.more)
          .watchPageBackdrop(.page(note.flaggedMarks.isEmpty ? reference.first?.kind : nil))
      }
      ActionsPage(note: note)
        .tag(PageID.actions)
        .watchPageBackdrop(.neutral)
    }
    .tabViewStyle(.verticalPage)
    #if DEBUG
      .task { if FixtureNotes.showsCommitments { shown = .toDo } }
    #endif
    .hiddenInAlwaysOn()
    .scrollInputBehavior(
      preferences.settings.noteDetail == .nextPage ? .enabled : .disabled,
      for: .handGestureShortcut
    )
    .onDisappear { player.stop() }
  }

  private func page(_ groups: [Group], flagged: Bool) -> some View {
    NotePage {
      if flagged && !note.flaggedMarks.isEmpty {
        FlaggedSection(note: note)
      }
      ForEach(groups) { group in
        VStack(alignment: .leading, spacing: Spacing.s) {
          KindHeader(
            Text(group.kind.heading()), systemImage: group.kind.systemImage,
            tint: group.kind.tint)
          ForEach(group.items, id: \.index) { entry in
            WristItemView(item: entry.item, noteID: note.noteID, index: entry.index)
          }
        }
      }
    }
  }
}

/// One page of a Note: a scroll view whose text starts on the screen's
/// leading margin (scene padding), groups `xl` apart.
private struct NotePage<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    ScrollViewReader { scroller in
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.xl) {
          content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scenePadding(.horizontal)
        // The page indicator sits inside the trailing scene margin, so the
        // text keeps a full margin clear of it as well as of the edge.
        .padding(.trailing, Self.pageIndicatorWidth)
      }
      .environment(\.pageScroller, scroller)
    }
  }

  /// The width watchOS gives the vertical page indicator at a page's
  /// trailing edge: a 6 pt column 2 pt from the edge, on 40 and 44 mm and at
  /// every text size. SwiftUI publishes no inset for it.
  private static var pageIndicatorWidth: CGFloat { 8 }
}

/// An Item's wrist text; a tap shows its full sentence and, while the
/// iPhone still has the audio, a control that replays its Evidence.
private struct WristItemView: View {
  let item: ItemContent
  let noteID: UUID
  let index: Int
  @Environment(WatchNotes.self) private var notes
  @Environment(\.motionPolicy) private var motion
  @Environment(\.watchStyle) private var style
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
        .font(.system(style.type.reading))
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      // A rounded rectangle, like a list row: a capsule squeezes two lines.
      .buttonBorderShape(.roundedRectangle)
      .accessibilityHint(
        isExpanded ? Text("Shows less") : Text("Shows more"))
      if isExpanded, let clip = notes.evidenceClip(noteID: noteID, item: index) {
        EvidencePlayControl(clip: clip, startMilliseconds: item.evidence.timestampMilliseconds)
      }
    }
  }
}

/// The Wearer's flagged Marks: what was said around each, with a control that
/// replays its Evidence while the iPhone still has the audio.
private struct FlaggedSection: View {
  let note: WatchNote
  @Environment(WatchNotes.self) private var notes
  @Environment(\.watchStyle) private var style

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      KindHeader(Text("Flagged"), systemImage: "flag.fill", tint: .secondary)
      ForEach(Array(note.flaggedMarks.enumerated()), id: \.offset) { position, flag in
        VStack(alignment: .leading, spacing: Spacing.xs) {
          Text(flag.summary)
            .font(.system(style.type.reading))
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
  }
}

extension EnvironmentValues {
  /// Scrolls the page of a Note a view is on.
  @Entry fileprivate var pageScroller: ScrollViewProxy?
}

/// Plays or stops one Evidence clip, and says under it when it cannot play,
/// scrolled into view: the button may be at the screen's bottom edge.
private struct EvidencePlayControl: View {
  let clip: URL
  let startMilliseconds: Int
  @Environment(EvidencePlayer.self) private var player
  @Environment(\.pageScroller) private var scroller
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    EvidenceButton(startMilliseconds: startMilliseconds, isPlaying: player.playing == clip) {
      Task { await player.toggle(clip) }
    }
    if let problem = player.problem, player.problemClip == clip {
      ProblemLabel(problem)
        .font(.footnote)
        .id(clip)
        .onAppear {
          withAnimation(motion.animation(.reveal)) { scroller?.scrollTo(clip, anchor: .bottom) }
        }
    }
  }
}

/// The first page: the meta line, the title and the one-liner, readable at a
/// glance.
private struct SummaryPage: View {
  let note: WatchNote
  @Environment(\.watchStyle) private var style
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
    NotePage {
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
          .font(.system(style.type.title).bold())
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        if !note.oneLiner.isEmpty {
          Text(note.oneLiner)
            .font(.system(style.type.reading))
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }
}

private struct ActionsPage: View {
  let note: WatchNote
  @Environment(WatchNotes.self) private var notes
  @Environment(\.dismiss) private var dismiss
  @State private var isConfirming = false

  var body: some View {
    // Not a List: Ask pushes its answer with `navigationDestination`, which
    // must not sit in a lazy container.
    NotePage {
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
    }
    .confirmationDialog("Delete this Note?", isPresented: $isConfirming) {
      Button("Delete", role: .destructive) {
        notes.delete(note.noteID)
        dismiss()
      }
    } message: {
      Text("Deletes it on iPhone too, with its Recording.")
    }
  }
}

private struct RemindersAction: View {
  let noteID: UUID
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    switch notes.deliveryState(noteID: noteID, destination: .reminders) {
    case .asked:
      Label("Adding on iPhone…", systemImage: "iphone")
        .font(.footnote)
    case .added:
      Label("Added to Reminders", systemImage: "checkmark.circle.fill")
        .font(.footnote)
    case .nothingToAdd:
      Label("Nothing to add", systemImage: "checklist")
        .font(.footnote)
    case .failed:
      VStack(alignment: .leading, spacing: Spacing.xs) {
        ProblemLabel(
          LocalizedStringResource("Couldn’t add. Check iPhone.")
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
