import DesignKit
import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI

/// One Note in a list, in two lines as Notes and Voice Memos have them
/// (DESIGN.md, iPhone Notes): the title with the time trailing, then what the
/// title does not already say. That second line is the one-liner when it adds
/// to the title, else the Mode and duration; a Note not ready shows where it
/// stands there instead, and a Note with open to-dos ends it with their
/// count. A Recording with no speech is one dimmed line. Play leads the
/// swipes; Delete and Retry trail; the context menu holds the rest.
struct NoteRow: View {
  let note: Note
  let player: RecordingPlayer
  let actions: NoteActions
  /// Where a Note zooms open from; nil where the Note list's zoom does not reach.
  var zoom: Namespace.ID?
  /// The date beside the time, where no day header above says it.
  var showsDate = false
  @Environment(\.noteCommands) private var commands
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var isPlaying: Bool { player.playingNoteID == note.id }
  private var canPlay: Bool { note.recording?.hasAudio == true }
  private var status: StatusIndicator? { StatusIndicator(status: note.status) }

  var body: some View {
    HStack(alignment: .center, spacing: Spacing.m) {
      NavigationLink(value: NoteRoute.note(note)) {
        content
          .padding(.vertical, Spacing.xxs)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      // Retry is a failed row's one trailing element; no chevron beside it.
      .navigationLinkIndicatorVisibility(note.status == .failed ? .hidden : .automatic)
      // The UI tests find a Note by its ID and read its status here.
      .accessibilityIdentifier("\(note.id.uuidString) \(note.status.rawValue)")
      .matchedTransitionSourceIfPresent(id: note.id, in: zoom)
      if note.status == .failed {
        Button("Retry", action: retry)
          .accessibilityIdentifier("Retry \(note.id.uuidString)")
          .buttonStyle(.bordered)
          .tint(Palette.accent)
      }
    }
    // Swipe actions take the system's colours, never lime (DESIGN.md, Colour).
    .swipeActions(edge: .leading) {
      if canPlay { playButton.tint(.gray) }
    }
    .swipeActions(edge: .trailing) {
      Button("Delete", systemImage: "trash", role: .destructive) {
        actions.delete([note], with: commands)
      }
      .tint(.red)
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
          .tint(.gray)
      }
    }
    .contextMenu {
      if note.status == .ready {
        ShareLink(item: ShareText.format(Delivery(note)), subject: Text(title))
        Button("Copy", systemImage: "doc.on.doc") { NoteActions.copy(note) }
        Button("Rename", systemImage: "pencil") { actions.rename(note) }
      }
      if canPlay { playButton }
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
      }
      Divider()
      Button("Delete", systemImage: "trash", role: .destructive) {
        actions.delete([note], with: commands)
      }
    }
  }

  private var title: String {
    note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt)
  }

  /// A ready Note in which nothing was said: no Items and no words.
  private var isEmpty: Bool {
    note.status == .ready && note.orderedItems.isEmpty
      && note.segments.allSatisfy { $0.text.trimmingCharacters(in: .whitespaces).isEmpty }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      firstLine
      if !isEmpty {
        secondLine
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// The title, and the time it was recorded trailing; at accessibility
  /// sizes the time goes under the title, which is never cut.
  private var firstLine: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
    return layout {
      Text(title)
        .font(.headline)
        .foregroundStyle(isEmpty ? .secondary : .primary)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
      if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
      // A Note without a title yet carries its time in its title.
      if !note.title.isEmpty || note.status == .ready {
        Text(when)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .fixedSize()
      }
    }
  }

  private var when: String {
    showsDate
      ? note.recordedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())
      : note.recordedAt.formatted(date: .omitted, time: .shortened)
  }

  @ViewBuilder private var secondLine: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
      if let status {
        StatusLabel(status)
          .font(.subheadline.weight(.semibold))
      } else if !Restatement.repeats(note.oneLiner, note.title) {
        Text(note.oneLiner)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      } else {
        Label {
          Text(facts)
        } icon: {
          Image(systemName: note.mode.systemImage)
        }
        .labelStyle(.tight)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
      }
      Spacer(minLength: 0)
      if openToDos > 0 {
        Label("\(openToDos)", systemImage: "checkmark.circle")
          .labelStyle(.tight)
          .font(.footnote.weight(.medium))
          .foregroundStyle(Palette.accent)
          .fixedSize()
          .accessibilityLabel(Text("\(openToDos) Not Done"))
      }
    }
  }

  private var openToDos: Int {
    note.status == .ready ? note.orderedItems.filter { $0.kind.isToDo && !$0.isDone }.count : 0
  }

  /// The Mode and the duration once known.
  private var facts: String {
    var parts: [String] = []
    if let mode = note.mode.wearerName() { parts.append(mode) }
    if let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
      parts.append(
        Duration.milliseconds(milliseconds).formatted(
          .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
    return parts.joined(separator: " · ")
  }

  private var playButton: some View {
    Button {
      player.toggle(note)
    } label: {
      if isPlaying {
        Label("Stop", systemImage: "stop.fill")
      } else {
        Label("Play Recording", systemImage: "play.fill")
      }
    }
  }

  private func retry() {
    let noteID = note.id
    Task { await commands.retry(noteID: noteID) }
  }
}

extension View {
  /// Marks a zoom source when there is a namespace to zoom in.
  @ViewBuilder func matchedTransitionSourceIfPresent(id: some Hashable, in namespace: Namespace.ID?)
    -> some View
  {
    if let namespace {
      matchedTransitionSource(id: id, in: namespace)
    } else {
      self
    }
  }
}
