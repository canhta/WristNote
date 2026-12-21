import DesignKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// One to-do, as in Reminders: the tick in the leading column, the title
/// after its priority marks, and one quiet meta line, a date past due in
/// red. On Up Next the Note's
/// title is a line under it and a tap opens the Note; in the Note the
/// details show under the title. A swipe ticks it; Play Evidence is the
/// leading swipe; the context menu adds it to Reminders, copies it, plays
/// its Evidence and, in the Note, corrects a misheard word in it.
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
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var tickWidth: CGFloat = 24
  @State private var showsAllDetails = false
  @State private var isAddingToReminders = false
  @State private var isCorrecting = false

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
      if correct != nil,
        !CorrectWordView.correctableWords(in: item.content.toDoTitle, of: note).isEmpty
      {
        Button("Correct a Word", systemImage: "character.cursor.ibeam") { isCorrecting = true }
      }
    }
    .sheet(isPresented: $isAddingToReminders) {
      RemindersSheet(note: note, choosing: item.position)
    }
    .sheet(isPresented: $isCorrecting) {
      if let correct {
        CorrectWordView(picking: item.content.toDoTitle, of: note, save: correct)
      }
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
      if showsKind || !parts.isEmpty {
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
    let glyph = item.priority.map {
      Text(Image(systemName: $0.systemImage))
        .foregroundStyle($0 == .high ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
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

  /// The meta line's facts: the due day first, red once it has passed, as
  /// in Reminders; then who, Unsure and In Reminders.
  private var parts: [MetaLine.Part] {
    var parts: [MetaLine.Part] = []
    if let due = item.due {
      parts.append(MetaLine.due(item.dueText(due), isOverdue: item.content.isOverdue(now: now)))
    }
    return parts + facts.map { MetaLine.Part(Text($0)) }
  }

  /// One footnote line that truncates at its end, the kind leading when
  /// shown.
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
        Text(item.kind.singularName)
          .fixedSize()
        if !parts.isEmpty && !isLarge { Text(verbatim: "·") }
      }
      if let factsText = MetaLine.text(parts) {
        factsText
          .lineLimit(isLarge ? nil : 1)
          .truncationMode(.tail)
          // At accessibility sizes the due date wraps, never cut.
          .fixedSize(horizontal: false, vertical: isLarge)
      }
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
    // Read as words, without the line's dots.
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      MetaLine.accessibilityLabel(
        parts: (showsKind ? [MetaLine.Part(Text(item.kind.singularName))] : []) + parts))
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

/// A row's meta line: its facts joined by " · " on screen, and read by
/// VoiceOver as words, never the dots; a due date past is red and said
/// "Overdue", never colour alone.
enum MetaLine {
  struct Part {
    let text: Text
    let spoken: Text

    init(_ text: Text, spoken: Text? = nil) {
      self.text = text
      self.spoken = spoken ?? text
    }
  }

  /// A due date, red and said "Overdue" once it has passed.
  static func due(_ text: String, isOverdue: Bool) -> Part {
    isOverdue
      ? Part(Text(text).foregroundStyle(Color.red), spoken: Text("Overdue, \(text)"))
      : Part(Text(text))
  }

  /// The facts as one line; nil when there are none.
  static func text(_ parts: [Part]) -> Text? {
    guard let first = parts.first?.text else { return nil }
    return parts.dropFirst().reduce(first) { $0 + Text(verbatim: " · ") + $1.text }
  }

  /// What VoiceOver says: `lead`, then each fact, apart.
  static func accessibilityLabel(_ lead: Text? = nil, parts: [Part]) -> Text {
    let spoken = (lead.map { [$0] } ?? []) + parts.map(\.spoken)
    guard let first = spoken.first else { return Text(verbatim: "") }
    return spoken.dropFirst().reduce(first) { $0 + Text(verbatim: ", ") + $1 }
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
