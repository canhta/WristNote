import DesignKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// One to-do, as in Reminders: the tick in the leading column, the title
/// after its priority marks, and one quiet meta line, a date past due in
/// red. On Up Next the Note's
/// title is a line under it and a tap opens the Note; in the Note the
/// details show under the title. A swipe ticks it, and in the Note deletes
/// it; Play Evidence is the leading swipe; the context menu adds it to
/// Reminders, copies it, plays its Evidence and, in the Note, corrects a
/// misheard word in it or deletes it.
struct ToDoRow: View {
  let item: Item
  let note: Note
  let player: RecordingPlayer
  /// Up Next: the Note's title in the meta line, and the row opens the Note.
  var showsNote = false
  /// The kind's name leads the meta line, where kinds are mixed.
  var showsKind = false
  /// Now, for whether the due date has passed.
  var now = Date.now
  /// Corrects a word everywhere in the Note, with Undo; nil on Up Next.
  var correct: ((_ heard: String, _ meant: String) -> Void)?
  @Environment(\.noteCommands) private var commands
  @Environment(Deletions.self) private var deletions
  @Environment(\.undoManager) private var undoManager
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var tickWidth: CGFloat = 24
  @State private var showsAllDetails = false
  @State private var isAddingToReminders = false
  @State private var isCorrecting = false

  var body: some View {
    // At accessibility sizes the tick sits above the words, which take the
    // full width, so a word as long as "Commitment" never breaks.
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
    layout {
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
      if !showsNote {
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
          .tint(.red)
      }
    }
    .swipeActions(edge: .leading) {
      if let replay { playButton(replay).tint(.gray) }
    }
    .contextMenu {
      if item.canBeAddedToReminders {
        Button("Add to Reminders", systemImage: "checklist") { isAddingToReminders = true }
      }
      Button("Copy", systemImage: "doc.on.doc") {
        UIPasteboard.general.string = wordsToCorrect
      }
      if let replay { playButton(replay) }
      if correct != nil, !CorrectWordView.correctableWords(in: wordsToCorrect, of: note).isEmpty {
        Button("Correct a Word", systemImage: "character.cursor.ibeam") { isCorrecting = true }
      }
      if !showsNote {
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
      }
    }
    .sheet(isPresented: $isAddingToReminders) {
      RemindersSheet(note: note, choosing: item.position)
    }
    .sheet(isPresented: $isCorrecting) {
      if let correct {
        CorrectWordView(picking: wordsToCorrect, of: note, save: correct)
      }
    }
    .sensoryFeedback(trigger: item.isDone) { _, isDone in
      (isDone ? Haptic.toDoTicked : .toDoUnticked).feedback
    }
  }

  /// What Copy copies and Correct a Word picks from: the title, then the
  /// details.
  private var wordsToCorrect: String {
    [item.content.toDoTitle, item.details].filter { !$0.isEmpty }.joined(separator: "\n")
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      title
        // The hairline between rows starts at the text, as in Reminders.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
      if !showsNote && !item.details.isEmpty {
        details
      }
      if !parts.isEmpty {
        metaLine
      }
      if showsNote {
        // The Note's name on a line of its own, as Reminders' Scheduled
        // list names each reminder's list: it truncates alone, never the
        // facts.
        Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
          .font(.footnote)
          .foregroundStyle(.secondary)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
          .truncationMode(.tail)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The system checklist tick: an empty circle, filled once done; both
  /// quiet, as the done to-do's text is.
  private var tick: some View {
    Button(action: toggleDone) {
      Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
        .font(.title3)
        .foregroundStyle(Color.secondary)
        .frame(width: tickWidth)
    }
    .buttonStyle(.borderless)
    // The glyph stays small; the target is 44 pt around it.
    .contentShape(Rectangle().inset(by: -10))
    .accessibilityLabel(Text(item.content.toDoTitle))
    .accessibilityValue(item.isDone ? Text("Done") : Text("Not Done"))
    .accessibilityHint(item.isDone ? Text("Marks it as not done") : Text("Marks it as done"))
  }

  /// The title after the priority's marks, as Reminders shows them: quiet,
  /// orange when high. VoiceOver says the priority in words.
  private var title: some View {
    let words = item.content.toDoTitle
    let text = Text(words).foregroundStyle(item.isDone ? .secondary : .primary)
    let line =
      item.priority.map {
        let glyph = Text(Image(systemName: $0.systemImage))
          .foregroundStyle($0 == .high ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
        return Text("\(glyph) \(text)")
      } ?? text
    return
      line
      // Never cut at accessibility sizes.
      .lineLimit(showsNote && !dynamicTypeSize.isAccessibilitySize ? 2 : nil)
      .accessibilityLabel(
        item.priority.map { Text("\(words), \($0.name()) priority") } ?? Text(words))
  }

  /// Up to two lines, a tap shows the rest; never cut at accessibility
  /// sizes, where two lines hold a few words.
  @ViewBuilder private var details: some View {
    let text = Text(item.details)
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
    if dynamicTypeSize.isAccessibilitySize {
      text
    } else {
      Button {
        showsAllDetails.toggle()
      } label: {
        text.lineLimit(showsAllDetails ? nil : 2)
      }
      .buttonStyle(.plain)
      .accessibilityHint(showsAllDetails ? Text("Shows less") : Text("Shows more"))
    }
  }

  /// Who (when not the Wearer and not named in the title), whether the
  /// Engine was unsure and whether it is in Reminders. The due date is
  /// apart, since it turns red; on Up Next the Note's name is a line of its
  /// own.
  private var facts: [String] {
    var facts: [String] = []
    if let owner = item.ownerFact { facts.append(owner) }
    if item.confidence <= 0.5 { facts.append(String(localized: "Unsure")) }
    if item.isInReminders { facts.append(String(localized: "In Reminders")) }
    return facts
  }

  /// The meta line's facts: the kind where kinds are mixed, then the due
  /// day, red once it has passed, as in Reminders; then who, Unsure and In
  /// Reminders.
  private var parts: [MetaLine.Part] {
    var parts: [MetaLine.Part] = []
    if showsKind { parts.append(MetaLine.Part(Text(item.kind.singularName))) }
    if let due = item.due {
      parts.append(MetaLine.due(item.dueText(due), isOverdue: item.content.isOverdue(now: now)))
    }
    return parts + facts.map { MetaLine.Part(Text($0)) }
  }

  /// One footnote line that truncates at its end; at accessibility sizes it
  /// wraps between facts, never cut.
  private var metaLine: some View {
    MetaLine(parts)
      .font(.footnote)
      .foregroundStyle(.secondary)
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

  /// Removes a wrong to-do from the Note, with Undo; a reminder made of it
  /// stays.
  private func delete() {
    deletions.delete(toDo: item, undoManager: undoManager)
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

extension Item {
  /// Whom it concerns, unless that is the Wearer, nobody known, or a name the
  /// title already says: an Ask is from them; any other Item names them.
  var ownerFact: String? {
    guard case .named(let name) = owner else {
      return owner == .others ? String(localized: "Others") : nil
    }
    let words = kind.isToDo ? content.toDoTitle : text
    guard !words.folded.contains(name.folded) else { return nil }
    return kind == .ask ? String(localized: "From \(name)") : name
  }

}

extension ItemKind {
  /// One Item's kind, where a list mixes them.
  var singularName: LocalizedStringResource {
    switch self {
    case .commitment: "Commitment"
    case .ask: "Ask"
    case .task: "Task"
    case .followUp: "Follow-up"
    case .decision: "Decision"
    case .keyPoint: "Key Point"
    case .term: "Term"
    case .reviewQuestion: "Review Question"
    case .openQuestion: "Open Question"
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
