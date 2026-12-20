import DesignKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// One to-do, as in Reminders: the tick in the leading column, the title
/// after its priority glyph, and one quiet meta line. On Up Next the meta
/// line ends with the Note's title and a tap opens the Note; in the Note the
/// details show under the title. A swipe ticks it; Play Evidence is the
/// leading swipe; the context menu adds it to Reminders, copies it and plays
/// its Evidence.
struct ToDoRow: View {
  let item: Item
  let note: Note
  let player: RecordingPlayer
  /// Up Next: the Note's title in the meta line, and the row opens the Note.
  var showsNote = false
  /// The kind's glyph and name lead the meta line, where kinds are mixed.
  var showsKind = false
  @Environment(\.noteCommands) private var commands
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var tickWidth: CGFloat = 24
  @State private var showsAllDetails = false
  @State private var isAddingToReminders = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
      tick
      if showsNote {
        NavigationLink(value: NoteRoute.note(note)) { content }
      } else {
        content
      }
    }
    // Swipe actions take the system's colours, never lime (DESIGN.md, Colour).
    .swipeActions(edge: .trailing) {
      Button(action: toggleDone) {
        if item.isDone {
          Label("Not Done", systemImage: "arrow.uturn.backward")
        } else {
          Label("Done", systemImage: "checkmark")
        }
      }
      .tint(.gray)
    }
    .swipeActions(edge: .leading) {
      if let replay { playButton(replay).tint(.gray) }
    }
    .contextMenu {
      if !item.isInReminders {
        Button("Add to Reminders", systemImage: "checklist") { isAddingToReminders = true }
      }
      Button("Copy", systemImage: "doc.on.doc") {
        UIPasteboard.general.string = item.content.toDoTitle
      }
      if let replay { playButton(replay) }
    }
    .sheet(isPresented: $isAddingToReminders) {
      RemindersSheet(note: note, choosing: item.position)
    }
    .sensoryFeedback(trigger: item.isDone) { _, isDone in
      (isDone ? Haptic.toDoTicked : .toDoUnticked).feedback
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      title
        // The hairline between rows starts at the text, as in Reminders.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
      if !showsNote && !item.details.isEmpty {
        details
      }
      if showsKind || !facts.isEmpty {
        metaLine
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The system checklist tick: an empty circle, filled in the kind's colour
  /// once done.
  private var tick: some View {
    Button(action: toggleDone) {
      Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
        .font(.title3)
        .foregroundStyle(item.isDone ? item.kind.tint : AnyShapeStyle(Color.secondary))
        .frame(width: tickWidth)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(Text(item.content.toDoTitle))
    .accessibilityValue(item.isDone ? Text("Done") : Text("Not Done"))
    .accessibilityHint(item.isDone ? Text("Marks it as not done") : Text("Marks it as done"))
  }

  /// The title after the priority's glyph in lime, as Reminders flags it.
  /// VoiceOver says the priority in words.
  private var title: some View {
    let words = item.content.toDoTitle
    let glyph = item.priority.map {
      Text(Image(systemName: $0.systemImage)).foregroundStyle(Palette.accent)
        + Text(verbatim: " ")
    }
    return
      ((glyph ?? Text(verbatim: ""))
      + Text(words).foregroundStyle(item.isDone ? .secondary : .primary))
      // Never cut at accessibility sizes.
      .lineLimit(showsNote && !dynamicTypeSize.isAccessibilitySize ? 2 : nil)
      .accessibilityLabel(
        item.priority.map { Text("\(words), \($0.name()) priority") } ?? Text(words))
  }

  /// Up to two lines; a tap shows the rest.
  private var details: some View {
    Button {
      showsAllDetails.toggle()
    } label: {
      Text(item.details)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(showsAllDetails ? nil : 2)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.plain)
    .accessibilityHint(showsAllDetails ? Text("Shows less") : Text("Shows more"))
  }

  /// Who (when not the Wearer), by when, whether the Engine was unsure,
  /// whether it is in Reminders, and on Up Next which Note it came from.
  private var facts: [String] {
    var facts: [String] = []
    if item.owner != .me, let owner = item.owner.label { facts.append(owner) }
    if let due = item.due { facts.append(item.dueText(due)) }
    if item.confidence <= 0.5 { facts.append(String(localized: "Unsure")) }
    if item.isInReminders { facts.append(String(localized: "In Reminders")) }
    if showsNote {
      facts.append(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
    }
    return facts
  }

  /// One footnote line that truncates at its end, the kind leading in its
  /// colour when shown.
  private var metaLine: some View {
    // At accessibility sizes the kind goes above the facts, which would
    // otherwise wrap in a narrow column beside it.
    let isLarge = dynamicTypeSize.isAccessibilitySize
    let layout =
      isLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
      : AnyLayout(HStackLayout(spacing: Spacing.xs))
    return layout {
      if showsKind {
        Label {
          Text(item.kind.toDoName)
        } icon: {
          Image(systemName: item.kind.systemImage)
        }
        .labelStyle(.tight)
        .foregroundStyle(item.kind.tint)
        .fixedSize()
        if !facts.isEmpty && !isLarge { Text(verbatim: "·") }
      }
      if !facts.isEmpty {
        Text(facts.joined(separator: " · "))
          .lineLimit(isLarge ? nil : 1)
          .truncationMode(.tail)
      }
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .combine)
  }

  private var replay: EvidenceReplay? { note.replay(of: item.evidence) }

  private func playButton(_ replay: EvidenceReplay) -> some View {
    let playback = RecordingPlayer.Playback.evidence(note.id, item: item.position)
    return Button {
      player.toggle(playback, of: note, replay: replay)
    } label: {
      if player.playing == playback {
        Label("Stop", systemImage: "stop.fill")
      } else {
        Label("Play Evidence", systemImage: "play.fill")
      }
    }
  }

  private func toggleDone() {
    let noteID = note.id
    let position = item.position
    let isDone = !item.isDone
    Task { await commands.markDone(isDone, item: position, ofNote: noteID) }
  }
}

extension Note {
  /// The stretch of the Recording that replays `evidence`; nil once the audio
  /// is deleted.
  func replay(of evidence: Evidence) -> EvidenceReplay? {
    guard let recording, recording.hasAudio else { return nil }
    return EvidenceReplay(
      evidence: evidence, segments: segments,
      recordingMilliseconds: recording.durationMilliseconds)
  }
}

extension ItemKind {
  /// One to-do's kind, where a list mixes them.
  fileprivate var toDoName: LocalizedStringResource {
    switch self {
    case .commitment: "Commitment"
    case .ask: "Ask"
    default: "Task"
    }
  }
}

extension ItemPriority {
  /// Reminders' priority marks as one glyph: one, two or three.
  var systemImage: String {
    switch self {
    case .low: "exclamationmark"
    case .medium: "exclamationmark.2"
    case .high: "exclamationmark.3"
    }
  }
}
