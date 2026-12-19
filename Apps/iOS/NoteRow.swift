import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// One Note in a list (DESIGN.md, Layout). A ready Note leads with its meta
/// line (Mode, time, duration, Series), then its title and one-liner, then
/// what the Wearer owes. A Note in progress leads with where it stands, in its
/// glyph, word and tone, with Retry as its one trailing control once it
/// failed. Play and Retry are also swipe actions and in the context menu.
struct NoteRow: View {
  let note: Note
  let player: RecordingPlayer
  /// Where a Note zooms open from; nil where the Note list's zoom does not reach.
  var zoom: Namespace.ID?
  @Environment(\.noteCommands) private var commands
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var isPlaying: Bool { player.playingNoteID == note.id }
  private var canPlay: Bool { note.recording?.hasAudio == true }

  var body: some View {
    // Retry trails the row, or goes under it at accessibility sizes, where
    // beside the text it would squeeze the title to a word a line.
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
      : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
    layout {
      NavigationLink(value: note) {
        Group {
          if let status = StatusIndicator(status: note.status) {
            inProgress(status)
          } else {
            ready
          }
        }
        .padding(.vertical, Spacing.xs)
        // The full width, so Retry sits on the trailing edge.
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
    .swipeActions(edge: .leading) {
      if canPlay {
        playButton
          .tint(Palette.accentFill)
      }
    }
    .swipeActions(edge: .trailing) {
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
          .tint(Palette.accentFill)
      }
    }
    .contextMenu {
      if canPlay { playButton }
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
      }
    }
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

  /// Meta line, title, one-liner, then the counts the Wearer acts on.
  private var ready: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Label {
        Text(facts)
      } icon: {
        Image(systemName: note.mode.systemImage)
      }
      .labelStyle(.tight)
      .font(.footnote)
      .foregroundStyle(.secondary)
      Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
        .font(.headline)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      if !note.oneLiner.isEmpty {
        Text(note.oneLiner)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
      counts
    }
  }

  /// Where the Note stands, then what it is: its Mode and time until it has a
  /// title.
  private func inProgress(_ status: StatusIndicator) -> some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      StatusLabel(status)
        .font(.subheadline.weight(.semibold))
      Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
        .font(.headline)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
    }
  }

  /// The Commitments in ink and the Flagged Marks in grey, each only when
  /// there are some; stacked at accessibility sizes.
  @ViewBuilder private var counts: some View {
    if commitments > 0 || marks > 0 {
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
        : AnyLayout(HStackLayout(spacing: Spacing.m))
      layout {
        if commitments > 0 {
          Label("\(commitments) Commitments", systemImage: ItemKind.commitment.systemImage)
            .foregroundStyle(Palette.accent)
        }
        if marks > 0 {
          Label("\(marks) Flagged Marks", systemImage: "flag.fill")
            .foregroundStyle(.secondary)
        }
      }
      .labelStyle(.tight)
      .font(.footnote.weight(.medium))
      .padding(.top, Spacing.xxs)
    }
  }

  private var marks: Int { note.flaggedMarks.count }
  private var commitments: Int { note.orderedItems.filter { $0.kind == .commitment }.count }

  /// The Mode, the time, the duration once known, the Series, and Partial,
  /// one line that wraps as a sentence at large sizes.
  private var facts: String {
    var parts: [String] = []
    if let mode = note.mode.wearerName() { parts.append(mode) }
    parts.append(note.recordedAt.formatted(date: .omitted, time: .shortened))
    if let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
      parts.append(
        Duration.milliseconds(milliseconds).formatted(
          .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
    if let series = note.series, !series.title.isEmpty { parts.append(eventTitle(series.title)) }
    if note.isPartial { parts.append(String(localized: "Partial")) }
    if note.source == .imported { parts.append(String(localized: "Imported")) }
    return parts.joined(separator: " · ")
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
