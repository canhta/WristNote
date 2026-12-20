import DesignKit
import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// One Note, read like a document (DESIGN.md, iPhone Note): the title, one
/// quiet meta line, and the one-liner when it says more than the title and
/// the first to-do; while the Note is not ready, where it stands; then either
/// its Items, the to-dos first in one list, or its full transcript; and at
/// the end, quietly, the details of how it was made.
struct NoteDetailView: View {
  let note: Note
  let player: RecordingPlayer
  @Environment(\.noteCommands) private var commands
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(\.motionPolicy) private var motion
  @Environment(\.dismiss) private var dismiss
  @State private var tab = Tab.note
  @State private var isAddingToReminders = false
  @State private var actions = NoteActions()
  @State private var rewrite = NoteRewrite()
  /// Whether the title in the content has scrolled under the toolbar, which
  /// then shows it.
  @State private var isTitleUnderToolbar = false

  enum Tab: Hashable {
    case note
    case transcript
  }

  private var canReplay: Bool { note.recording?.hasAudio == true }

  var body: some View {
    ScrollViewReader { proxy in
      list
        #if DEBUG
          .task {
            guard FixtureRecording.scrollsToEnd else { return }
            try? await Task.sleep(for: .seconds(1))
            proxy.scrollTo(Self.endID, anchor: .bottom)
          }
        #endif
    }
  }

  #if DEBUG
    /// The last row, for a screenshot of the Note's end.
    private static let endID = "end"
  #endif

  private var list: some View {
    List {
      Section {
        header
          .listRowBackground(Color.clear)
          .listRowInsets(.top, 0)
        if let status = StatusIndicator(status: note.status) {
          statusBlock(status)
            .listRowBackground(Color.clear)
            .padding(.top, Spacing.s)
        }
        if !note.segments.isEmpty {
          Picker("Show", selection: $tab) {
            Text("Note").tag(Tab.note)
            Text("Transcript").tag(Tab.transcript)
          }
          .pickerStyle(.segmented)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: Spacing.s, leading: 0, bottom: 0, trailing: 0))
        }
      }
      .listRowSeparator(.hidden)
      switch tab {
      case .note: items
      case .transcript: transcript
      }
      if let problem = player.problem {
        Section { ProblemLabel(problem) }
      }
      if tab == .note {
        details
      }
      #if DEBUG
        if FixtureRecording.scrollsToEnd {
          Color.clear.frame(height: 1).listRowBackground(Color.clear).id(Self.endID)
        }
      #endif
    }
    // Content starts right under the toolbar: the header is the title.
    .contentMargins(.top, Spacing.s, for: .scrollContent)
    .onScrollGeometryChange(for: Bool.self) { geometry in
      geometry.contentOffset.y + geometry.contentInsets.top > Self.titleScrollDistance
    } action: { _, isUnder in
      isTitleUnderToolbar = isUnder
    }
    .navigationTitle(Text(title))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      // The system's inline title, shown only once the header's title has
      // scrolled under the toolbar, so it is never on screen twice.
      ToolbarItem(placement: .principal) {
        Text(title)
          .font(.headline)
          .lineLimit(1)
          .opacity(isTitleUnderToolbar ? 1 : 0)
          .animation(motion.animation(.state), value: isTitleUnderToolbar)
          .accessibilityHidden(!isTitleUnderToolbar)
      }
      if note.status == .ready {
        if note.orderedItems.contains(where: \.kind.isToDo) {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Add to Reminders", systemImage: "checklist") { isAddingToReminders = true }
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          ShareLink(
            item: ShareText.format(Delivery(note)),
            subject: Text(title)
          )
        }
      }
      ToolbarItem(placement: .topBarTrailing) {
        moreMenu
      }
    }
    .sheet(isPresented: $isAddingToReminders) {
      RemindersSheet(note: note)
    }
    .noteActions(actions)
    .noteRewrite(rewrite, of: note)
    .task { actions.onDelete = { _ in dismiss() } }
    .onDisappear { player.stop() }
    #if DEBUG
      .task { if FixtureRecording.showsTranscript { tab = .transcript } }
      .task { if FixtureRecording.addsToReminders { isAddingToReminders = true } }
    #endif
  }

  private var title: String {
    note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt)
  }

  /// How far the content scrolls before the header's title is under the
  /// toolbar: past the meta line and most of the title.
  private static let titleScrollDistance: CGFloat = 56

  /// More: Rename, Write Again With…, Copy, and Delete, which asks first.
  private var moreMenu: some View {
    Menu("More", systemImage: "ellipsis") {
      if note.status == .ready {
        Button("Rename", systemImage: "pencil") { actions.rename(note) }
        if !note.segments.isEmpty {
          RewriteMenu(note: note, rewrite: rewrite)
        }
        Button("Copy", systemImage: "doc.on.doc") { NoteActions.copy(note) }
        Divider()
      }
      Button("Delete", systemImage: "trash", role: .destructive) {
        actions.delete([note], with: commands)
      }
    }
  }

  /// The title at display size, one quiet meta line, and the one-liner when
  /// it says more than the title and the to-dos. The toolbar shows the
  /// title only once this one has scrolled under it.
  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        Text(title)
          .font(.title.bold())
          .accessibilityAddTraits(.isHeader)
        Text(facts)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      if showsOneLiner {
        Text(note.oneLiner)
          .font(.body)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The one-liner shows unless it only says again the title or a to-do.
  private var showsOneLiner: Bool {
    !Restatement.repeats(note.oneLiner, note.title)
      && !toDos.contains { Restatement.repeats(note.oneLiner, $0.content.toDoTitle) }
  }

  /// The Mode, when it was recorded, how long, the calendar event, Partial
  /// and Imported.
  private var facts: String {
    var parts: [String] = []
    if let mode = note.mode.wearerName() { parts.append(mode) }
    parts.append(note.recordedAt.formatted(.dateTime.weekday().day().month().hour().minute()))
    if let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
      parts.append(
        Duration.milliseconds(milliseconds).formatted(
          .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
    if let event = note.calendarEvent, !event.title.isEmpty {
      parts.append(eventTitle(event.title))
    }
    if note.isPartial { parts.append(String(localized: "Partial")) }
    if note.source == .imported { parts.append(String(localized: "Imported")) }
    return parts.joined(separator: " · ")
  }

  /// Where a Note that is not ready stands, in place of its Items: the state,
  /// one sentence of where the Recording is, and Retry once it failed.
  private func statusBlock(_ status: StatusIndicator) -> some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      StatusLabel(status)
        .font(.headline)
      Group {
        switch note.status {
        case .recording:
          Text("Your Watch is still recording.")
        case .syncing:
          switch note.source {
          case .watch: Text("Your Watch is still sending the Recording.")
          case .iPhone: Text("This iPhone is still recording.")
          case .imported: Text("The file is still being imported.")
          }
        case .queued:
          if let retryAt = note.retryAt {
            if let problem = note.problem {
              Text(problem.wearerText())
            }
            Text("Trying again \(retryAt, format: .relative(presentation: .named)).")
          } else if let blockText = engineSetup.blockText {
            Text(blockText)
          } else {
            Text("The audio is still on this iPhone.")
          }
        case .processing:
          Text("The audio is still on this iPhone.")
        case .failed:
          Text((note.problem ?? .other).wearerText())
          Text("The audio is still on this iPhone.")
          if !engineSetup.hasOpenAIKey {
            Text("With your OpenAI key, OpenAI takes over when this iPhone can't.")
          }
        case .ready:
          EmptyView()
        }
      }
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      if note.status == .failed {
        Button {
          let noteID = note.id
          Task { await commands.retry(noteID: noteID) }
        } label: {
          // Drawn in black: as a Label in a prominent button the glyph takes
          // the tint and vanishes into the lime fill.
          HStack(spacing: Spacing.s) {
            Image(systemName: "arrow.clockwise")
            Text("Retry")
          }
          .foregroundStyle(Palette.onAccent)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.accentFill)
        .padding(.top, Spacing.xs)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The Note's to-dos, open first, then by due date and priority.
  private var toDos: [Item] { ToDoOrder.sorted(note.orderedItems) }

  /// The to-dos in one list, what the Wearer acts on; then, quieter, each
  /// other kind under its header (Follow-ups, Decisions), the Template's
  /// sections, the Flagged Marks, and the reference kinds.
  @ViewBuilder private var items: some View {
    let toDos = toDos
    if !toDos.isEmpty {
      let kinds = Set(toDos.map(\.kind))
      let mixed = kinds.count > 1
      Section {
        ForEach(toDos) { item in
          ToDoRow(item: item, note: note, player: player, showsKind: mixed)
        }
      } header: {
        // One kind is named by its header; mixed kinds by each row.
        if !mixed, let kind = kinds.first {
          KindHeader(Text(kind.heading()), systemImage: kind.systemImage, tint: kind.tint)
        }
      }
    }
    ForEach([ItemKind.followUp, .decision], id: \.self) { kind in
      kindSection(kind)
    }
    ForEach(note.sections, id: \.heading) { section in
      Section {
        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
          Text(line)
        }
      } header: {
        Text(section.heading)
          .font(.headline)
          .foregroundStyle(Color.primary)
          .textCase(nil)
          .accessibilityAddTraits(.isHeader)
      }
    }
    if !note.flaggedMarks.isEmpty {
      Section {
        ForEach(Array(note.flaggedMarks.enumerated()), id: \.offset) { index, flag in
          FlaggedMarkRow(flag: flag, index: index, note: note, player: player)
        }
      } header: {
        KindHeader(Text("Flagged"), systemImage: "flag.fill", tint: .secondary)
      }
    }
    ForEach(ItemKind.reference, id: \.self) { kind in
      kindSection(kind)
    }
    if note.status == .ready && note.orderedItems.isEmpty {
      Section { Text("Nothing to act on in this Recording.").foregroundStyle(.secondary) }
    }
  }

  @ViewBuilder private func kindSection(_ kind: ItemKind) -> some View {
    let items = note.orderedItems.filter { $0.kind == kind }
    if !items.isEmpty {
      Section {
        ForEach(items) { item in
          ItemRow(item: item, note: note, player: player)
        }
      } header: {
        KindHeader(Text(kind.heading()), systemImage: kind.systemImage, tint: kind.tint)
      }
    }
  }

  @ViewBuilder private var transcript: some View {
    Section {
      ForEach(note.segments.sorted { $0.startMilliseconds < $1.startMilliseconds }) { segment in
        TranscriptRow(segment: segment, note: note, player: player, canReplay: canReplay)
      }
    } footer: {
      if !canReplay {
        Text("The audio was deleted.")
      }
    }
  }

  /// How the Note was made and where it went: its Template, who transcribed
  /// and wrote it, its deliveries, its Series and the start sound. Quiet, and
  /// last.
  @ViewBuilder private var details: some View {
    let writtenWithTemplate = note.status == .ready && !note.segments.isEmpty
    let stages = note.status == .ready ? note.stages : nil
    let attendees = note.calendarEvent?.attendees ?? []
    if writtenWithTemplate || stages != nil || !note.deliveries.isEmpty || note.series != nil
      || note.noticeGiven || !attendees.isEmpty
    {
      Section("Details") {
        if writtenWithTemplate {
          NoteTemplateRows(note: note, rewrite: rewrite)
        }
        if !attendees.isEmpty {
          LabeledContent("Invited") { Text(attendees.formatted(.list(type: .and))) }
        }
        if let stages {
          if let transcription = stages.transcription {
            LabeledContent("Transcription") { Text(transcription.transcriberName) }
          }
          LabeledContent("Writing") { Text(stages.writing.writerName) }
        }
        ForEach(note.deliveries, id: \.destination) { record in
          LabeledContent {
            if record.succeeded {
              Label("Delivered", systemImage: "checkmark.circle")
                .labelStyle(.tight)
            } else {
              Label("Failed", systemImage: "exclamationmark.triangle")
                .labelStyle(.tight)
                .foregroundStyle(Palette.attention)
            }
          } label: {
            Text(record.destinationName)
          }
        }
        if let series = note.series {
          LabeledContent("Series") { Text(eventTitle(series.title)) }
        }
        if note.noticeGiven {
          Text("Start sound played before recording")
        }
      }
    }
  }
}

/// An Item that is not a to-do: its sentence and one meta line, quiet. Play
/// Evidence is the leading swipe; the context menu copies it or plays it.
private struct ItemRow: View {
  let item: Item
  let note: Note
  let player: RecordingPlayer

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      Text(item.text)
      if !facts.isEmpty {
        Text(facts.joined(separator: " · "))
          .font(.footnote)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .evidenceActions(
      copying: item.text, playback: .evidence(note.id, item: item.position),
      replay: note.replay(of: item.evidence), note: note, player: player)
  }

  /// Who, by when, and whether the Engine was unsure. The Wearer and an
  /// unknown owner say nothing, so they are left out.
  private var facts: [String] {
    var facts: [String] = []
    if item.owner != .me, let owner = item.owner.label { facts.append(owner) }
    if let due = item.due { facts.append(item.dueText(due)) }
    if item.confidence <= 0.5 { facts.append(String(localized: "Unsure")) }
    return facts
  }
}

private struct FlaggedMarkRow: View {
  let flag: FlaggedMark
  let index: Int
  let note: Note
  let player: RecordingPlayer

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      Text(flag.summary)
      Label(
        Duration.milliseconds(flag.markMilliseconds).formatted(.time(pattern: .minuteSecond)),
        systemImage: "flag.fill"
      )
      .labelStyle(.tight)
      .font(Typography.liveNumerals(.footnote))
      .foregroundStyle(.secondary)
    }
    .evidenceActions(
      copying: flag.summary, playback: .flag(note.id, index: index),
      replay: note.replay(of: flag.evidence), note: note, player: player)
  }
}

extension View {
  /// Play Evidence as the leading swipe and in the context menu, beside Copy.
  fileprivate func evidenceActions(
    copying text: String, playback: RecordingPlayer.Playback, replay: EvidenceReplay?,
    note: Note, player: RecordingPlayer
  ) -> some View {
    let play = Button {
      if let replay { player.toggle(playback, of: note, replay: replay) }
    } label: {
      if player.playing == playback {
        Label("Stop", systemImage: "stop.fill")
      } else {
        Label("Play Evidence", systemImage: "play.fill")
      }
    }
    return
      self
      .swipeActions(edge: .leading) {
        if replay != nil { play.tint(.gray) }
      }
      .contextMenu {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
        if replay != nil { play }
      }
  }
}

private struct TranscriptRow: View {
  let segment: Segment
  let note: Note
  let player: RecordingPlayer
  let canReplay: Bool
  @Environment(\.noteCommands) private var commands
  @State private var isCorrecting = false

  var body: some View {
    let playback = RecordingPlayer.Playback.segment(note.id, segment: segment.id)
    let isPlaying = player.playing == playback
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Button {
        player.toggle(
          playback, of: note,
          replay: EvidenceReplay(
            startMilliseconds: segment.startMilliseconds,
            durationMilliseconds: segment.durationMilliseconds))
      } label: {
        Label(
          Duration.milliseconds(segment.startMilliseconds).formatted(.time(pattern: .minuteSecond)),
          systemImage: isPlaying ? "stop.fill" : "play.fill"
        )
        .labelStyle(.tight)
        .font(Typography.liveNumerals(.footnote))
        .foregroundStyle(.secondary)
      }
      .buttonStyle(.borderless)
      .disabled(!canReplay)
      .accessibilityLabel(isPlaying ? Text("Stop") : Text("Play from here"))
      Group {
        if segment.text.isEmpty {
          Text("No words heard.")
        } else {
          Text(segment.text)
        }
      }
      .textSelection(.enabled)
    }
    .swipeActions {
      if !segment.text.isEmpty {
        Button("Correct a Word", systemImage: "pencil") { isCorrecting = true }
      }
    }
    .contextMenu {
      if !segment.text.isEmpty {
        Button("Correct a Word", systemImage: "pencil") { isCorrecting = true }
      }
    }
    .sheet(isPresented: $isCorrecting) {
      CorrectWordView(segment: segment) { heard, meant in
        let noteID = note.id
        let segmentID = segment.id
        Task {
          await commands.correct(noteID: noteID, segmentID: segmentID, heard: heard, meant: meant)
        }
      }
    }
  }
}

extension Item {
  /// The due day, and the time when one was said or set.
  func dueText(_ due: Date) -> String {
    dueHasTime
      ? due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
      : due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
  }
}

extension Owner {
  /// Nil when nobody is known to own it.
  var label: String? {
    switch self {
    case .me: String(localized: "Me")
    case .others: String(localized: "Others")
    case .named(let name): name
    case .unknown: nil
    }
  }
}

extension DeliveryRecord {
  /// The Destination's name as the Wearer knows it.
  var destinationName: String {
    switch destination {
    case .reminders: String(localized: "Reminders")
    default: destination.rawValue
    }
  }
}

extension EngineName {
  /// Who transcribed a Note, in the Wearer's words.
  fileprivate var transcriberName: LocalizedStringResource {
    switch self {
    case .apple: "This iPhone"
    case .openAI: "OpenAI"
    }
  }

  /// Who wrote a Note, in the Wearer's words.
  fileprivate var writerName: LocalizedStringResource {
    switch self {
    case .apple: "Apple Intelligence"
    case .openAI: "OpenAI"
    }
  }
}
