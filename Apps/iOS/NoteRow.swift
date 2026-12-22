import DesignKit
import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI

/// One Note in a list, in two lines as Notes and Voice Memos have them
/// (DESIGN.md, iPhone Notes): the title with the time trailing, then what the
/// title does not already say. That second line leads with the duration, so
/// two Notes of one title differ there, then the one-liner when it adds to
/// the title, else the Mode; a Note not ready says where it stands and why
/// instead, and a Note with open to-dos ends it with how many, in words.
/// Play leads the swipes; Delete and Retry trail; the context menu holds the
/// rest. Delete hides the Note at once and offers Undo (`Deletions`). A
/// failed row trails Retry, or Replace Key when OpenAI refused the key, since
/// sending the same key again would fail the same way. A Note in which
/// nothing was heard is never listed (`heardNothing`).
struct NoteRow: View {
  let note: Note
  let player: RecordingPlayer
  let actions: NoteActions
  /// Where a Note zooms open from; nil where the Note list's zoom does not reach.
  var zoom: Namespace.ID?
  /// The date beside the time, where no day header above says it.
  var showsDate = false
  @Environment(\.noteCommands) private var commands
  @Environment(Deletions.self) private var deletions
  @Environment(\.undoManager) private var undoManager
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.editMode) private var editMode
  @Environment(EngineSetupModel.self) private var engineSetup

  private var isPlaying: Bool { player.playingNoteID == note.id }
  private var canPlay: Bool { note.recording?.hasAudio == true }
  private var status: StatusIndicator? { StatusIndicator(status: note.status) }
  /// While selecting, a row is only a choice: no chevron, no Retry.
  private var isEditing: Bool { editMode?.wrappedValue.isEditing == true }
  private var showsRetry: Bool { note.status == .failed && !isEditing }
  private var keyRefused: Bool { note.status == .failed && note.problem == .keyProblem }

  var body: some View {
    // At accessibility sizes Retry goes under the row's text, which keeps
    // the full width.
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
      : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
    layout {
      NavigationLink(value: NoteRoute.note(note)) {
        content
          .padding(.vertical, Spacing.xxs)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      // Retry is a failed row's one trailing element; no chevron beside it,
      // and none while selecting.
      .navigationLinkIndicatorVisibility(
        note.status == .failed || isEditing ? .hidden : .automatic
      )
      // The UI tests find a Note by its ID and read its status here.
      .accessibilityIdentifier("\(note.id.uuidString) \(note.status.rawValue)")
      .matchedTransitionSourceIfPresent(id: note.id, in: zoom)
      if showsRetry {
        // A quiet system button in the app's tint, the label colour: lime
        // is Record's alone (DESIGN.md, Colour).
        Group {
          if keyRefused && engineSetup.hasOpenAIKey {
            Button("Replace Key") { actions.replaceKey() }
          } else if keyRefused {
            Button("Add Key") { actions.replaceKey() }
          } else {
            Button("Retry", action: retry)
              .accessibilityIdentifier("Retry \(note.id.uuidString)")
          }
        }
        .buttonStyle(RowButtonStyle())
      }
    }
    // Swipe actions take the system's colours, never lime (DESIGN.md, Colour).
    .swipeActions(edge: .leading) {
      if canPlay { playButton.tint(.gray) }
    }
    .swipeActions(edge: .trailing) {
      Button("Delete", systemImage: "trash", role: .destructive) {
        deletions.delete(notes: [note.id], undoManager: undoManager)
      }
      .tint(.red)
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
          .tint(.gray)
      }
    }
    .contextMenu {
      // Share and Copy only where there is something to share.
      if note.status == .ready && !note.heardNothing {
        ShareLink(item: ShareText.format(Delivery(note)), subject: Text(title))
        Button("Copy", systemImage: "doc.on.doc") { NoteActions.copy(note) }
        Button("Rename", systemImage: "pencil") { actions.rename(note) }
      }
      if canPlay { playButton }
      if keyRefused && engineSetup.hasOpenAIKey {
        Button("Replace Key", systemImage: "key") { actions.replaceKey() }
      } else if keyRefused {
        Button("Add Key", systemImage: "key") { actions.replaceKey() }
      }
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
      }
      Divider()
      Button("Delete", systemImage: "trash", role: .destructive) {
        deletions.delete(notes: [note.id], undoManager: undoManager)
      }
    }
  }

  /// The Note's title; until it has one, its Mode ("Memo"), or "New
  /// Recording" while the Mode is not known. The time trails it either way.
  private var title: String {
    if note.title.isEmpty && note.status != .ready {
      return note.mode.wearerName() ?? String(localized: "New Recording")
    }
    return note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt)
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      firstLine
      secondLine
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
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        // Never cut at accessibility sizes: the row grows instead.
        .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
      if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
      Text(when)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize()
    }
  }

  private var when: String {
    showsDate
      ? note.recordedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())
      : note.recordedAt.formatted(date: .omitted, time: .shortened)
  }

  /// One line that truncates; a status wraps rather than cut the reason
  /// (Vietnamese runs long), and every line wraps at accessibility sizes,
  /// where the to-do count goes under it.
  private var secondLine: some View {
    let isLarge = dynamicTypeSize.isAccessibilitySize
    let layout =
      isLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
    return layout {
      if let status {
        // Where it stands and why, in its tone, then how long it is, quiet.
        MetaLine(statusParts(status), wraps: true)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      } else {
        MetaLine(facts.map { MetaLine.Part(Text($0)) })
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      if !isLarge { Spacer(minLength: 0) }
      if openToDos > 0 {
        Text("\(openToDos) to-dos")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .fixedSize()
      }
    }
  }

  /// The state's glyph and why, semibold in its tone; then the duration. A
  /// waiting tone is the line's own secondary, applied once: secondary on
  /// secondary would be too faint to read.
  private func statusParts(_ status: StatusIndicator) -> [MetaLine.Part] {
    let reason = reason(status)
    let words = Text("\(Text(Image(systemName: status.systemImage))) \(reason)")
      .fontWeight(.semibold)
    let head = status.tone == .waiting ? words : words.foregroundStyle(status.tone.style)
    return [MetaLine.Part(head, spoken: Text(reason))]
      + (duration.map { [MetaLine.Part(Text($0))] } ?? [])
  }

  private var openToDos: Int {
    note.status == .ready
      ? note.orderedItems.filter { $0.kind.isToDo && !$0.isDone && !deletions.isHidden($0) }.count
      : 0
  }

  private var duration: String? {
    guard let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 else {
      return nil
    }
    return Duration.milliseconds(milliseconds).formatted(
      .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
  }

  /// A ready Note's facts: always the duration first, then the one-liner
  /// when it says more than the title, else the Mode.
  private var facts: [String] {
    var parts: [String] = []
    if let duration { parts.append(duration) }
    if !Restatement.repeats(note.oneLiner, note.title) {
      parts.append(note.oneLiner)
    } else if let mode = note.mode.wearerName() {
      parts.append(mode)
    }
    return parts
  }

  /// Why a Note is not ready yet, in a few words: what it waits for, or
  /// what went wrong.
  private func reason(_ status: StatusIndicator) -> String {
    switch note.status {
    case .queued:
      if note.waitsForNetwork || note.problem == .noConnection {
        return String(localized: "Waiting for connection")
      }
      if let retryAt = note.retryAt {
        return String(
          localized: "Trying again at \(retryAt.formatted(date: .omitted, time: .shortened))")
      }
      switch engineSetup.block {
      case .openAIKeyNeeded: return String(localized: "Waiting for your key")
      case .openAIAgreementNeeded: return String(localized: "Waiting for you to agree")
      case .appleIntelligenceUnavailable:
        return String(localized: "Waiting for Apple Intelligence")
      case .onDeviceTranscriptionUnavailable:
        return String(localized: "Waiting for transcription")
      case nil: return status.title
      }
    case .failed:
      return note.problem?.rowText() ?? status.title
    case .ready, .recording, .syncing, .processing:
      return status.title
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

/// The system's bordered button at its compact size, with a hit area at
/// least 44 points tall (HIG) around it: a tap just above or below the
/// capsule still presses it, not the row.
private struct RowButtonStyle: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button(configuration)
      .buttonStyle(.bordered)
      .frame(minHeight: 44)
      .contentShape(.rect)
      // The capsule's own press wins over this one, so a tap fires once.
      .onTapGesture { configuration.trigger() }
  }
}
