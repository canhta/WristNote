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
/// rest. A failed row trails Retry, or Replace Key when OpenAI refused the
/// key, since sending the same key again would fail the same way. A Note in which nothing was heard is never listed (`heardNothing`).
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
          if keyRefused {
            Button("Replace Key") { actions.replaceKey() }
          } else {
            Button("Retry", action: retry)
              .accessibilityIdentifier("Retry \(note.id.uuidString)")
          }
        }
        .buttonStyle(.bordered)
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
      // Share and Copy only where there is something to share.
      if note.status == .ready && !note.heardNothing {
        ShareLink(item: ShareText.format(Delivery(note)), subject: Text(title))
        Button("Copy", systemImage: "doc.on.doc") { NoteActions.copy(note) }
        Button("Rename", systemImage: "pencil") { actions.rename(note) }
      }
      if canPlay { playButton }
      if keyRefused {
        Button("Replace Key", systemImage: "key") { actions.replaceKey() }
      }
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
      }
      Divider()
      Button("Delete", systemImage: "trash", role: .destructive) {
        actions.delete([note], with: commands)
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

  /// One line that truncates (a status, two); at accessibility sizes it
  /// wraps, and the to-do count goes under it.
  private var secondLine: some View {
    let isLarge = dynamicTypeSize.isAccessibilitySize
    let layout =
      isLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
    return layout {
      if let status {
        // Where it stands and why, in its tone, then how long it is: one
        // sentence that wraps to a second line rather than cut the reason
        // (Vietnamese runs long), and freely at accessibility sizes.
        let reason = reason(status)
        Label {
          Text(statusLine(reason))
        } icon: {
          Image(systemName: status.systemImage)
        }
        .labelStyle(.tight)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(status.tone.style)
        .lineLimit(isLarge ? nil : 2)
        .fixedSize(horizontal: false, vertical: true)
        // VoiceOver reads the words, not the separator.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([reason, duration].compactMap { $0 }.joined(separator: ", "))
      } else {
        Text(facts.joined(separator: " · "))
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(isLarge ? nil : 1)
          .fixedSize(horizontal: false, vertical: isLarge)
          // VoiceOver reads the facts apart, not the separators.
          .accessibilityLabel(facts.joined(separator: ", "))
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

  /// Why, in its tone, then ` · ` and the duration, quiet: one run of
  /// text, so it wraps as a sentence.
  private func statusLine(_ reason: String) -> AttributedString {
    var line = AttributedString(reason)
    if let duration {
      var tail = AttributedString(" · \(duration)")
      tail.foregroundColor = .secondary
      tail.font = .subheadline
      line += tail
    }
    return line
  }

  private var openToDos: Int {
    note.status == .ready ? note.orderedItems.filter { $0.kind.isToDo && !$0.isDone }.count : 0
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
