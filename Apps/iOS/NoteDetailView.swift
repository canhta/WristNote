import DesignKit
import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI
import UIKit

/// One Note, read like a document (DESIGN.md, iPhone Note): the title, one
/// quiet meta line, the Recording's player, and the one-liner when it says
/// more than the title; while the Note is not ready, where it stands; then
/// either its Items, the to-dos first in one list, or its full transcript;
/// and at the end, quietly, the details of how it was made.
struct NoteDetailView: View {
  let note: Note
  let player: RecordingPlayer
  @Environment(\.noteCommands) private var commands
  @Environment(Deletions.self) private var deletions
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(\.motionPolicy) private var motion
  @State private var tab = Tab.note
  @State private var isAddingToReminders = false
  @State private var isCorrectingAWord = false
  /// The last correction, which More and the system's Undo take back.
  @State private var lastCorrection: WordCorrection?
  @Environment(\.undoManager) private var undoManager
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
        ToolbarItem(placement: .topBarTrailing) {
          ShareLink(
            item: ShareText.format(Delivery(note)),
            subject: Text(title)
          )
        }
      }
      ToolbarItem(placement: .topBarTrailing) {
        moreMenu
          .rewriteConfirmation(rewrite, of: note, from: .menu)
      }
    }
    .sheet(isPresented: $isAddingToReminders) {
      RemindersSheet(note: note)
    }
    .sheet(isPresented: $isCorrectingAWord) {
      CorrectWordView(note: note) { heard, meant in correct(heard, as: meant) }
    }
    .alert(
      Text("This Recording can’t be played."),
      isPresented: Binding(
        get: { failedRowPlayback }, set: { if !$0 { player.stop() } })
    ) {}
    .noteActions(actions)
    .noteRewrite(rewrite, of: note)
    .onDisappear { player.stop() }
    #if DEBUG
      .task { if FixtureRecording.showsTranscript { tab = .transcript } }
      .task { if FixtureRecording.addsToReminders { isAddingToReminders = true } }
      .task {
        if FixtureRecording.correctsAWord {
          tab = .transcript
          isCorrectingAWord = true
        }
      }
    #endif
  }

  /// Playing a row's Evidence, a Flagged Mark or a paragraph failed: said in
  /// an alert, since the row may be anywhere. The player's own failure is
  /// said under it.
  private var failedRowPlayback: Bool {
    guard let failed = player.failedPlayback, failed.noteID == note.id else { return false }
    return failed != .recording(note.id)
  }

  private var title: String {
    note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt)
  }

  /// How far the content scrolls before the header's title is under the
  /// toolbar: past the meta line and most of the title.
  private static let titleScrollDistance: CGFloat = 56

  /// More: Correct a Word, Add to Reminders while a to-do is not there yet,
  /// Rename, Write Again With…, Copy; for a failed Note, Replace Key when
  /// OpenAI refused it, and Retry; then Delete, which hides the Note at once
  /// and offers Undo on the Notes list.
  private var moreMenu: some View {
    Menu("More", systemImage: "ellipsis") {
      if note.status == .ready {
        if let lastCorrection {
          Button("Undo Correction", systemImage: "arrow.uturn.backward") {
            undo(lastCorrection)
          }
          Divider()
        }
        if hasWords {
          Button("Correct a Word", systemImage: "character.cursor.ibeam") {
            isCorrectingAWord = true
          }
        }
        if note.orderedItems.contains(where: { $0.canBeAddedToReminders && !deletions.isHidden($0) }
        ) {
          Button("Add to Reminders", systemImage: "checklist") { isAddingToReminders = true }
        }
        Button("Rename", systemImage: "pencil") { actions.rename(note) }
        if !note.segments.isEmpty {
          RewriteMenu(note: note, rewrite: rewrite)
        }
        Button("Copy", systemImage: "doc.on.doc") { NoteActions.copy(note) }
        Divider()
      }
      if note.status == .failed {
        // As beside the status: a refused key is replaced, not sent again.
        if note.problem == .keyProblem {
          if engineSetup.hasOpenAIKey {
            Button("Replace Key", systemImage: "key") { actions.replaceKey() }
          } else {
            Button("Add Key", systemImage: "key") { actions.replaceKey() }
          }
        }
        Button("Retry", systemImage: "arrow.clockwise", action: retry)
        Divider()
      }
      Button("Delete", systemImage: "trash", role: .destructive) {
        deletions.delete(notes: [note.id], undoManager: undoManager)
      }
    }
  }

  /// The title at display size, one quiet meta line, the Recording's
  /// player, and the one-liner when it says more than the title. The toolbar
  /// shows the title only once this one has scrolled under it.
  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        // Never cut, at any size (DESIGN.md, Layout).
        Text(title)
          .font(.title.bold())
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        MetaLine(facts.map { MetaLine.Part(Text($0)) }, wraps: true)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      if showsPlayer {
        RecordingScrubber(note: note, player: player)
      }
      if showsOneLiner {
        Text(note.oneLiner)
          .font(.body)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The player shows once the Recording's audio is whole on this iPhone,
  /// and until it is deleted.
  private var showsPlayer: Bool {
    guard let recording = note.recording, recording.hasAudio, recording.durationMilliseconds > 0
    else { return false }
    return [.queued, .processing, .ready, .failed].contains(note.status)
  }

  /// The one-liner shows unless it says again what the screen already says:
  /// the same as the title, or a to-do listed under it. One that adds, as a
  /// to-do's when or why, stays.
  private var showsOneLiner: Bool {
    !note.oneLiner.isEmpty
      && !(Restatement.repeats(note.oneLiner, title) && Restatement.repeats(title, note.oneLiner))
      && !toDos.contains { Restatement.repeats(note.oneLiner, $0.text) }
  }

  /// The Mode, when it was recorded, how long (unless the player under it
  /// says so), the calendar event, Partial and Imported. A Note without a
  /// title yet is called by its Mode and time, so its meta line gives only
  /// the day.
  private var facts: [String] {
    var parts: [String] = []
    if note.title.isEmpty && note.status != .ready {
      parts.append(note.recordedAt.formatted(.dateTime.weekday().day().month()))
    } else {
      if let mode = note.mode.wearerName() { parts.append(mode) }
      parts.append(note.recordedAt.formatted(.dateTime.weekday().day().month().hour().minute()))
    }
    if !showsPlayer, let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
      parts.append(
        Duration.milliseconds(milliseconds).formatted(
          .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
    if let event = note.calendarEvent, !event.title.isEmpty {
      parts.append(eventTitle(event.title))
    }
    if note.isPartial { parts.append(String(localized: "Partial")) }
    if note.source == .imported { parts.append(String(localized: "Imported")) }
    return parts
  }

  /// Where a Note that is not ready stands, in place of its Items: the state,
  /// one sentence of where the Recording is, and Retry once it failed.
  private func statusBlock(_ status: StatusIndicator) -> some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      failedAwareStatus(status)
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
          // The head says the cause as the row does; this says it in full,
          // unless the cause is unknown and the head said all there is.
          if let problem = note.problem, problem != .other {
            Text(problem.wearerText())
          }
          Text("The audio is still on this iPhone.")
          if note.problem == .keyProblem {
            // The refused key may since have been removed: then a new one is
            // added, not replaced.
            if !engineSetup.hasOpenAIKey {
              Text("Add a key to write this Note.")
            }
          } else if !engineSetup.hasOpenAIKey {
            Text("With your OpenAI key, OpenAI takes over when this iPhone can’t.")
          }
        case .ready:
          EmptyView()
        }
      }
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      if note.status == .failed {
        // Quiet, as on the row: lime is Record's alone. A refused key is
        // replaced, not sent again; saving the new one makes the Note.
        Group {
          if note.problem == .keyProblem {
            if engineSetup.hasOpenAIKey {
              Button("Replace Key") { actions.replaceKey() }
            } else {
              Button("Add Key") { actions.replaceKey() }
            }
          } else {
            Button("Retry", action: retry)
          }
        }
        .buttonStyle(.bordered)
        .padding(.top, Spacing.xs)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func retry() {
    let noteID = note.id
    Task { await commands.retry(noteID: noteID) }
  }

  /// The state's glyph and word; a failed Note says why, in the row's words.
  private func failedAwareStatus(_ status: StatusIndicator) -> some View {
    Group {
      if note.status == .failed {
        Label((note.problem ?? .other).rowText(), systemImage: status.systemImage)
          .labelStyle(.tight)
          .foregroundStyle(status.tone.style)
      } else {
        StatusLabel(status)
      }
    }
  }

  /// The Note's to-dos, open first, then by due date and priority, less one
  /// deleted and waiting out its Undo.
  private var toDos: [Item] {
    ToDoOrder.sorted(note.orderedItems).filter { !deletions.isHidden($0) }
  }

  /// The to-dos in one list, what the Wearer acts on; then the Template's
  /// sections, less what the one-liner already says; then, quieter, the
  /// other Items and the Flagged Marks: a kind with two or more under its
  /// header, the single ones together, each named by its kind.
  @ViewBuilder private var items: some View {
    let toDos = toDos
    if !toDos.isEmpty {
      let kinds = Set(toDos.map(\.kind))
      let mixed = kinds.count > 1
      Section {
        ForEach(toDos) { item in
          ToDoRow(item: item, note: note, player: player, showsKind: mixed) { heard, meant in
            correct(heard, as: meant)
          }
        }
      } header: {
        // One kind is named by its header; mixed kinds by each row.
        if !mixed, let kind = kinds.first {
          SectionHeading(Text(kind.heading()))
        }
      }
    }
    ForEach(sections, id: \.heading) { section in
      Section {
        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
          Text(line)
        }
      } header: {
        SectionHeading(Text(section.heading))
      }
    }
    // The sections the Recording never touched, named on one quiet line
    // instead of cards as loud as the ones with something to say.
    let untouched = notDiscussedHeadings
    if !untouched.isEmpty {
      Section {
        Text("Not discussed: \(untouched.formatted(.list(type: .and)))")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .listRowBackground(Color.clear)
      }
    }
    let groups = otherGroups
    let singles = groups.filter { $0.rows.count == 1 }.flatMap(\.rows)
    ForEach(groups) { group in
      if group.rows.count > 1 {
        Section {
          ForEach(group.rows) { row in
            OtherRow(row: row, note: note, player: player, showsKind: false)
          }
        } header: {
          SectionHeading(group.heading)
        }
      } else if group.id == groups.first(where: { $0.rows.count == 1 })?.id {
        // The single ones, together where the first of them falls.
        Section {
          ForEach(singles) { row in
            OtherRow(row: row, note: note, player: player, showsKind: true)
          }
        }
      }
    }
    if note.status == .ready && note.orderedItems.isEmpty && sections.isEmpty && !hasWords {
      Section { Text("No words heard.").foregroundStyle(.secondary) }
    }
  }

  /// Whether the transcript holds any words.
  private var hasWords: Bool { note.segments.contains { !$0.text.isEmpty } }

  /// The Template's sections, without the lines that only say again part of
  /// the one-liner shown above them; a section left empty goes, and so does
  /// one that was not discussed.
  private var sections: [(heading: String, lines: [String])] {
    note.sections.compactMap { section in
      guard !section.isNotDiscussed else { return nil }
      let lines = section.lines.filter {
        !(showsOneLiner && Restatement.repeatsAnyClause($0, of: note.oneLiner))
      }
      return lines.isEmpty ? nil : (section.heading, lines)
    }
  }

  /// The headings of the Template's sections the Recording never touched.
  private var notDiscussedHeadings: [String] {
    note.sections.filter(\.isNotDiscussed).map(\.heading)
  }

  /// The Items that are not to-dos and the Flagged Marks, by kind: Follow-ups
  /// and Decisions, then Flagged, then the reference kinds.
  private var otherGroups: [OtherGroup] {
    func group(_ kind: ItemKind) -> OtherGroup {
      OtherGroup(
        id: kind.rawValue, heading: Text(kind.heading()),
        rows: note.orderedItems.filter { $0.kind == kind }.map { .item($0) })
    }
    let flagged = OtherGroup(
      id: "flagged", heading: Text("Flagged"),
      rows: note.flaggedMarks.enumerated().map { .flag($1, index: $0) })
    return ([group(.followUp), group(.decision), flagged] + ItemKind.reference.map(group))
      .filter { !$0.rows.isEmpty }
  }

  @ViewBuilder private var transcript: some View {
    Section {
      ForEach(transcriptSegments) { segment in
        TranscriptRow(
          segment: segment, note: note, player: player, canReplay: canReplay
        ) {
          heard, meant in correct(heard, as: meant)
        }
      }
    } footer: {
      if !canReplay {
        Text("The audio was deleted.")
      }
    }
  }

  private var transcriptSegments: [Segment] {
    note.segments.sorted { $0.startMilliseconds < $1.startMilliseconds }
  }

  /// Corrects every match of `heard` in the Note, and offers to take
  /// it back: in More, and as the system's Undo (shake).
  private func correct(_ heard: String, as meant: String) {
    let noteID = note.id
    Task {
      guard let correction = await commands.correct(noteID: noteID, heard: heard, meant: meant)
      else { return }
      lastCorrection = correction
      undoManager?.registerUndo(withTarget: note) { [commands] _ in
        Task { @MainActor in
          lastCorrection = nil
          await commands.undo(correction)
        }
      }
      undoManager?.setActionName(String(localized: "Correction"))
    }
  }

  /// Takes the last correction back.
  private func undo(_ correction: WordCorrection) {
    lastCorrection = nil
    undoManager?.removeAllActions(withTarget: note)
    Task { await commands.undo(correction) }
  }

  /// How the Note was made and where it went: its Template, who transcribed
  /// and wrote it, its deliveries, its Series and the start sound. Quiet, and
  /// last.
  @ViewBuilder private var details: some View {
    // Default says nothing: the row shows only a Template the Wearer chose.
    let writtenWithTemplate =
      note.status == .ready && !note.segments.isEmpty
      && note.appliedTemplate.map { $0.id != .default } == true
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

/// A Note section's heading, the word alone in the primary colour: a glyph
/// beside it would read as a row's (Commitments' circle as a tick).
struct SectionHeading: View {
  let title: Text

  init(_ title: Text) {
    self.title = title
  }

  var body: some View {
    // `Color.primary`, not `.primary`: a List section header resolves the
    // hierarchical `.primary` to its own secondary grey.
    title
      .font(.headline)
      .foregroundStyle(Color.primary)
      .textCase(nil)
      .accessibilityAddTraits(.isHeader)
  }
}

/// The Items that are not to-dos, or the Flagged Marks, of one kind.
private struct OtherGroup: Identifiable {
  let id: String
  let heading: Text
  let rows: [OtherRow.Content]
}

/// An Item that is not a to-do, or a Flagged Mark: its sentence and one meta
/// line, quiet, led by its kind's word where kinds share a section. Play
/// Evidence is the leading swipe; the context menu copies it or plays it.
private struct OtherRow: View {
  enum Content: Identifiable {
    case item(Item)
    case flag(FlaggedMark, index: Int)

    var id: String {
      switch self {
      case .item(let item): "item-\(item.position)"
      case .flag(_, let index): "flag-\(index)"
      }
    }
  }

  let row: Content
  let note: Note
  let player: RecordingPlayer
  let showsKind: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xxs) {
      Text(text)
      if !metaParts.isEmpty {
        MetaLine(metaParts)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // Read as words, without the line's dots: the sentence, then its facts.
    .accessibilityElement(children: .combine)
    .evidenceActions(
      copying: text, playback: playback, replay: note.replay(of: evidence), note: note,
      player: player)
  }

  private var text: String {
    switch row {
    case .item(let item): item.text
    case .flag(let flag, _): flag.summary
    }
  }

  private var kindName: LocalizedStringResource {
    switch row {
    case .item(let item): item.kind.singularName
    case .flag: "Flagged"
    }
  }

  private var evidence: Evidence {
    switch row {
    case .item(let item): item.evidence
    case .flag(let flag, _): flag.evidence
    }
  }

  private var playback: RecordingPlayer.Playback {
    switch row {
    case .item(let item): .evidence(note.id, item: item.position)
    case .flag(_, let index): .flag(note.id, index: index)
    }
  }

  /// A Flagged Mark's moment in the Recording; an Item's kind where kinds
  /// share a section, who, by when (red once past) and whether the Engine
  /// was unsure.
  private var metaParts: [MetaLine.Part] {
    switch row {
    case .flag(let flag, _):
      let time = Duration.milliseconds(flag.markMilliseconds).formatted(
        .time(pattern: .minuteSecond))
      return [MetaLine.Part(Text("Flagged at \(time)").monospacedDigit())]
    case .item(let item):
      var parts: [MetaLine.Part] = []
      if showsKind { parts.append(MetaLine.Part(Text(kindName))) }
      if let owner = item.ownerFact { parts.append(MetaLine.Part(Text(owner))) }
      if let due = item.due {
        parts.append(MetaLine.due(item.dueText(due), isOverdue: item.content.isOverdue(now: .now)))
      }
      if item.confidence <= 0.5 { parts.append(MetaLine.Part(Text("Unsure"))) }
      return parts
    }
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
  let correct: (_ heard: String, _ meant: String) -> Void
  @State private var isCorrecting = false

  var body: some View {
    let playback = RecordingPlayer.Playback.segment(note.id, segment: segment.id)
    let isPlaying = player.playing == playback
    VStack(alignment: .leading, spacing: 0) {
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
        // Quiet, never the tint; a 44 pt target around the small time,
        // which pulls into the row's top margin rather than over the words.
        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .padding(.top, -Spacing.s)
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
    // Swipe actions take the system's colours, never lime (DESIGN.md,
    // Colour); untinted, one is a blank capsule in Dark Mode.
    .swipeActions {
      if !segment.text.isEmpty {
        Button("Correct a Word", systemImage: "character.cursor.ibeam") { isCorrecting = true }
          .tint(.gray)
      }
    }
    .contextMenu {
      if !segment.text.isEmpty {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = segment.text }
        Button("Correct a Word", systemImage: "character.cursor.ibeam") { isCorrecting = true }
      }
    }
    .sheet(isPresented: $isCorrecting) {
      CorrectWordView(picking: segment.text, of: note, save: correct)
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
