import DesignKit
import NoteKit
import SwiftUI

/// One Note in a list: its Mode tile, title and one-liner, then when, how
/// long and which Series, with counts of its Flagged Marks and Commitments and
/// a status pill while it is not ready. Retry for a failed Note and play for
/// one whose audio is still here.
struct NoteRow: View {
  let note: Note
  let player: RecordingPlayer
  /// Where a Note zooms open from; nil where the Note list's zoom does not reach.
  var zoom: Namespace.ID?
  @Environment(\.retryNote) private var retryNote
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      NavigationLink(value: note) {
        HStack(alignment: .top, spacing: Spacing.m) {
          if !dynamicTypeSize.isAccessibilitySize {
            ModeTile(mode: note.mode)
          }
          VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
              .font(.headline)
              .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            if !note.oneLiner.isEmpty {
              Text(note.oneLiner)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
            meta
            if let pill = StatusPill(status: note.status) {
              StatusPillLabel(pill)
            }
          }
        }
        .padding(.vertical, Spacing.xs)
      }
      // The UI tests find a Note by its ID and read its status here.
      .accessibilityIdentifier("\(note.id.uuidString) \(note.status.rawValue)")
      .matchedTransitionSourceIfPresent(id: note.id, in: zoom)
      if note.status == .failed {
        Button {
          let noteID = note.id
          Task { await retryNote(noteID) }
        } label: {
          IconButtonLabel(
            title: LocalizedStringKey("Retry"), systemImage: "arrow.clockwise.circle.fill")
        }
        .accessibilityIdentifier("Retry \(note.id.uuidString)")
        .font(.title2)
        .foregroundStyle(Palette.attention)
        .buttonStyle(.borderless)
      }
      if note.recording?.hasAudio == true {
        let isPlaying = player.playingNoteID == note.id
        Button {
          player.toggle(note)
        } label: {
          IconButtonLabel(
            title: isPlaying ? LocalizedStringKey("Stop") : LocalizedStringKey("Play Recording"),
            systemImage: isPlaying ? "stop.circle.fill" : "play.circle.fill")
        }
        .font(.title2)
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(Palette.accent)
        .buttonStyle(.borderless)
      }
    }
  }

  /// When, how long, which Series, then glyph counts. One line of text that
  /// wraps as a sentence at large sizes.
  private var meta: some View {
    HStack(spacing: Spacing.s) {
      Text(facts)
        .foregroundStyle(.secondary)
      Group {
        if marks > 0 {
          Label("\(marks)", systemImage: "flag.fill")
            .accessibilityLabel(Text("\(marks) Flagged Marks"))
        }
        if commitments > 0 {
          Label("\(commitments)", systemImage: ItemKind.commitment.systemImage)
            .accessibilityLabel(Text("\(commitments) Commitments"))
        }
      }
      .fontWeight(.medium)
      .labelStyle(CompactLabelStyle())
      .foregroundStyle(Palette.accent)
    }
    .font(.footnote)
  }

  private var marks: Int { note.flaggedMarks.count }
  private var commitments: Int { note.orderedItems.filter { $0.kind == .commitment }.count }

  /// The time, the duration once known, the Series, and Partial. The Mode is
  /// the tile, and the status the pill.
  private var facts: String {
    // An untitled Note's placeholder title already gives the time.
    var parts: [String] =
      note.title.isEmpty && note.status != .ready
      ? [] : [note.recordedAt.formatted(date: .omitted, time: .shortened)]
    if let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
      parts.append(
        Duration.milliseconds(milliseconds).formatted(
          .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
    if dynamicTypeSize.isAccessibilitySize, let mode = note.mode.wearerName() {
      parts.append(mode)
    }
    if let series = note.series, !series.title.isEmpty { parts.append(series.title) }
    if note.isPartial { parts.append(String(localized: "Partial")) }
    return parts.joined(separator: " · ")
  }
}

/// A glyph and a number, tight together.
private struct CompactLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: Spacing.xxs) {
      configuration.icon
      configuration.title
    }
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

/// An icon-only button's label with the HIG's 44 by 44 pt tap area, however
/// small the symbol. The title is what VoiceOver reads.
struct IconButtonLabel: View {
  let title: LocalizedStringKey
  let systemImage: String

  var body: some View {
    Label(title, systemImage: systemImage)
      .labelStyle(.iconOnly)
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(.rect)
  }
}
