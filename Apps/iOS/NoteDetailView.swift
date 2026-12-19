import DesignKit
import DestinationKit
import NoteKit
import PipelineKit
import SwiftUI

/// One Note, read like a document (DESIGN.md, Layout): a meta line or two,
/// the title and the one-liner; while the Note is not ready, where it stands;
/// then either its Items, what the Wearer owes first, or its full transcript;
/// and at the end, quietly, the details of how it was made.
struct NoteDetailView: View {
  let note: Note
  let player: RecordingPlayer
  @Environment(\.noteCommands) private var commands
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(\.motionPolicy) private var motion
  @ScaledMetric(relativeTo: .footnote) private var metaGlyphWidth: CGFloat = 20
  @State private var tab = Tab.note
  @State private var isAddingToReminders = false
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
    }
    .sheet(isPresented: $isAddingToReminders) {
      RemindersSheet(note: note)
    }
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

  /// The meta line (and the event's, when there is one), the title at display
  /// size and the one-liner. The toolbar shows the title only once this one
  /// has scrolled under it.
  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        Label {
          Text(facts)
        } icon: {
          Image(systemName: note.mode.systemImage)
        }
        if let event = note.calendarEvent {
          Label {
            Text(eventFacts(event))
          } icon: {
            Image(systemName: "calendar")
          }
        }
      }
      .labelStyle(TightLabelStyle(glyphWidth: metaGlyphWidth))
      .font(.footnote)
      .foregroundStyle(.secondary)
      Text(title)
        .font(.title.bold())
        .accessibilityAddTraits(.isHeader)
      if !note.oneLiner.isEmpty {
        Text(note.oneLiner)
          .font(.body)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The Mode, when it was recorded, how long, and Partial.
  private var facts: String {
    var parts: [String] = []
    if let mode = note.mode.wearerName() { parts.append(mode) }
    parts.append(note.recordedAt.formatted(.dateTime.weekday().day().month().hour().minute()))
    if let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
      parts.append(
        Duration.milliseconds(milliseconds).formatted(
          .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
    }
    if note.isPartial { parts.append(String(localized: "Partial")) }
    if note.source == .imported { parts.append(String(localized: "Imported")) }
    return parts.joined(separator: " · ")
  }

  /// The calendar event and who was invited.
  private func eventFacts(_ event: CalendarContext) -> String {
    var parts = [eventTitle(event.title)]
    if !event.attendees.isEmpty { parts.append(event.attendees.formatted(.list(type: .and))) }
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
            Text("With your own OpenAI key, OpenAI takes over when this iPhone can't.")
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
          // Drawn in white: as a Label in a prominent button the glyph takes
          // the ink tint and vanishes into the ink fill.
          HStack(spacing: Spacing.s) {
            Image(systemName: "arrow.clockwise")
            Text("Retry")
          }
          .foregroundStyle(.white)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.accentFill)
        .padding(.top, Spacing.xs)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// What the Wearer acts on first (Commitments, Tasks, Asks, Follow-ups,
  /// Decisions), then the Template's sections, the Flagged Marks, and the rest.
  @ViewBuilder private var items: some View {
    ForEach(ItemKind.actionable, id: \.self) { kind in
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
          FlaggedMarkRow(
            flag: flag, index: index, replay: replay(of: flag), note: note, player: player)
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
          ItemRow(item: item, replay: replay(of: item), note: note, player: player)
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
        Text("The audio of this Recording has been deleted.")
      }
    }
  }

  /// How the Note was made and where it went: its Template, who transcribed
  /// and wrote it, its deliveries, its Series and the start sound. Quiet, and
  /// last.
  @ViewBuilder private var details: some View {
    let writtenWithTemplate = note.status == .ready && !note.segments.isEmpty
    let stages = note.status == .ready ? note.stages : nil
    if writtenWithTemplate || stages != nil || !note.deliveries.isEmpty || note.series != nil
      || note.noticeGiven
    {
      Section("Details") {
        if writtenWithTemplate {
          NoteTemplateRows(note: note)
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

  private func replay(of flag: FlaggedMark) -> EvidenceReplay? {
    guard canReplay, let recording = note.recording else { return nil }
    return EvidenceReplay(
      evidence: flag.evidence, segments: note.segments,
      recordingMilliseconds: recording.durationMilliseconds)
  }

  private func replay(of item: Item) -> EvidenceReplay? {
    guard canReplay, let recording = note.recording else { return nil }
    return EvidenceReplay(
      evidence: item.evidence, segments: note.segments,
      recordingMilliseconds: recording.durationMilliseconds)
  }
}

/// An Item: a to-do with its tick in the leading column, its title, its
/// details and one meta line; any other Item as its sentence and meta line.
/// The rows of a kind share one inset-grouped section, split by hairlines.
private struct ItemRow: View {
  let item: Item
  let replay: EvidenceReplay?
  let note: Note
  let player: RecordingPlayer
  @Environment(\.noteCommands) private var commands
  @ScaledMetric(relativeTo: .body) private var tickWidth: CGFloat = 24
  @State private var showsAllDetails = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
      if item.kind.isToDo {
        tick
      }
      EvidenceLayout {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          title
            // The hairline between rows starts at the text, as in Reminders.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
          if item.kind.isToDo && !item.details.isEmpty {
            details
          }
          if !facts.isEmpty {
            factsLine
          }
        }
      } evidence: {
        if let replay {
          let playback = RecordingPlayer.Playback.evidence(note.id, item: item.position)
          EvidenceButton(
            startMilliseconds: replay.startMilliseconds, isPlaying: player.playing == playback
          ) {
            player.toggle(playback, of: note, replay: replay)
          }
        }
      }
    }
  }

  /// The system checklist tick: an empty circle, filled in the kind's colour
  /// once done.
  private var tick: some View {
    Button {
      let noteID = note.id
      let position = item.position
      let isDone = !item.isDone
      Task { await commands.markDone(isDone, item: position, ofNote: noteID) }
    } label: {
      Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
        .font(.title3)
        .foregroundStyle(item.isDone ? item.kind.tint : AnyShapeStyle(Color.secondary))
        .frame(width: tickWidth)
    }
    .buttonStyle(.borderless)
    .sensoryFeedback(.selection, trigger: item.isDone)
    .accessibilityLabel(Text(item.content.toDoTitle))
    .accessibilityValue(item.isDone ? Text("Done") : Text("Not Done"))
    .accessibilityHint(item.isDone ? Text("Marks it as not done") : Text("Marks it as done"))
  }

  /// The title, after Reminders' priority marks in ink: "!", "!!" or "!!!"
  /// for low, medium or high. VoiceOver says the priority in words.
  private var title: some View {
    let words = item.kind.isToDo ? item.content.toDoTitle : item.text
    let marks = item.priority.map {
      Text($0.marks).foregroundStyle(Palette.accent) + Text(verbatim: " ")
    }
    return
      ((marks ?? Text(verbatim: ""))
      + Text(words).foregroundStyle(item.isDone ? .secondary : .primary))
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
    .accessibilityHint(
      showsAllDetails ? Text("Shows fewer details") : Text("Shows all the details"))
  }
}

/// A line of a Note with its Evidence as the one trailing control, on the
/// first line's baseline; at accessibility sizes the Evidence goes under the
/// text, which keeps the full width.
private struct EvidenceLayout<Content: View, Evidence: View>: View {
  @ViewBuilder let content: Content
  @ViewBuilder let evidence: Evidence
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 0) {
        content
        evidence
      }
    } else {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
        content
        Spacer(minLength: 0)
        evidence
      }
    }
  }
}

extension ItemRow {
  /// Who, by when, whether the Engine was unsure, and whether it is in
  /// Reminders. An unknown owner says nothing, so it is left out.
  fileprivate var facts: [String] {
    var facts: [String] = []
    if let owner = item.owner.label { facts.append(owner) }
    if let due = item.due { facts.append(item.dueText(due)) }
    if item.confidence <= 0.5 { facts.append(String(localized: "Unsure")) }
    if item.isInReminders { facts.append(String(localized: "In Reminders")) }
    return facts
  }

  /// The facts on one line that truncates at its end, with the person glyph
  /// in front only when the whole line still fits.
  fileprivate var factsLine: some View {
    let line = facts.joined(separator: " · ")
    let hasOwner = item.owner.label != nil
    return ViewThatFits(in: .horizontal) {
      if hasOwner {
        Label(line, systemImage: "person").labelStyle(.tight).fixedSize()
      }
      Text(line).lineLimit(1).truncationMode(.tail)
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
  }
}

private struct FlaggedMarkRow: View {
  let flag: FlaggedMark
  let index: Int
  let replay: EvidenceReplay?
  let note: Note
  let player: RecordingPlayer

  var body: some View {
    EvidenceLayout {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(flag.summary)
        Label(
          Duration.milliseconds(flag.markMilliseconds).formatted(.time(pattern: .minuteSecond)),
          systemImage: "flag.fill"
        )
        .labelStyle(.tight)
        .font(Typography.liveNumerals(.footnote))
        .foregroundStyle(.secondary)
      }
    } evidence: {
      if let replay {
        let playback = RecordingPlayer.Playback.flag(note.id, index: index)
        EvidenceButton(
          startMilliseconds: replay.startMilliseconds, isPlaying: player.playing == playback
        ) {
          player.toggle(playback, of: note, replay: replay)
        }
      }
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

extension ItemPriority {
  /// Reminders' marks: one for low, two for medium, three for high.
  fileprivate var marks: String {
    switch self {
    case .low: "!"
    case .medium: "!!"
    case .high: "!!!"
    }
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
