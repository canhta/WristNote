import DesignKit
import DestinationKit
import NoteKit
import SwiftUI

/// One Note, read like a document: its Mode, title and one-liner with meta
/// chips, then either its Items by kind, Commitments first, each kind headed
/// by its glyph and colour, or its full transcript.
struct NoteDetailView: View {
  let note: Note
  let player: RecordingPlayer
  @Environment(\.retryNote) private var retryNote
  @Environment(EngineSetupModel.self) private var engineSetup
  @State private var tab = Tab.note

  enum Tab: Hashable {
    case note
    case transcript
  }

  private var canReplay: Bool { note.recording?.hasAudio == true }

  var body: some View {
    List {
      Section {
        header
          .listRowBackground(Color.clear)
          .listRowInsets(
            EdgeInsets(top: 0, leading: Spacing.xs, bottom: Spacing.s, trailing: Spacing.xs))
        if !note.segments.isEmpty {
          Picker("Show", selection: $tab) {
            Text("Note").tag(Tab.note)
            Text("Transcript").tag(Tab.transcript)
          }
          .pickerStyle(.segmented)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 0, leading: Spacing.xs, bottom: 0, trailing: Spacing.xs))
        }
      }
      if note.calendarEvent != nil || note.series != nil {
        eventAndSeries
      }
      switch tab {
      case .note: items
      case .transcript: transcript
      }
      if tab == .note && note.status == .ready && !note.segments.isEmpty {
        NoteTemplateSection(note: note)
      }
      if let problem = player.problem {
        Section { ProblemLabel(problem) }
      }
      if !note.deliveries.isEmpty {
        Section("Delivered To") {
          ForEach(note.deliveries, id: \.destination) { record in
            Label(
              record.destinationName,
              systemImage: record.succeeded ? "checkmark.circle" : "exclamationmark.triangle"
            )
            .badge(record.succeeded ? Text("Delivered") : Text("Failed"))
          }
        }
      }
      if note.status == .queued {
        Section {
          if let retryAt = note.retryAt {
            if let problem = note.problem {
              Text(problem.wearerText())
            }
            Text("Trying again \(retryAt, format: .relative(presentation: .named)).")
              .foregroundStyle(.secondary)
          } else if let blockText = engineSetup.blockText {
            Text(blockText)
              .foregroundStyle(.secondary)
          }
        }
      }
      if note.status == .failed {
        Section {
          Text((note.problem ?? .other).wearerText())
          Text("The audio is still on this iPhone.")
            .foregroundStyle(.secondary)
          if !engineSetup.hasOpenAIKey {
            Text("With your own OpenAI key, OpenAI takes over when this iPhone can't.")
              .foregroundStyle(.secondary)
          }
          Button("Retry", systemImage: "arrow.clockwise") {
            let noteID = note.id
            Task { await retryNote(noteID) }
          }
        }
      }
      if note.status == .ready, let stages = note.stages {
        Section("Made By") {
          if let transcription = stages.transcription {
            LabeledContent("Transcription") { Text(transcription.transcriberName) }
          }
          LabeledContent("Writing") { Text(stages.writing.writerName) }
        }
      }
    }
    .navigationTitle(note.mode.wearerName() ?? String(localized: "Note"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if note.status == .ready {
        ToolbarItem(placement: .topBarTrailing) {
          ShareLink(
            item: ShareText.format(Delivery(note)),
            subject: Text(
              note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
          )
        }
      }
    }
    .onDisappear { player.stop() }
    #if DEBUG
      .task { if FixtureRecording.showsTranscript { tab = .transcript } }
    #endif
  }

  /// The Mode, the title at display size, the one-liner, then when, how long
  /// and where the Note stands as chips.
  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      HStack(spacing: Spacing.s) {
        ModeTile(mode: note.mode)
        Text(note.mode.wearerName() ?? String(localized: "Note"))
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Palette.accent)
      }
      .accessibilityElement(children: .combine)
      Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
        .font(.title.bold())
        .accessibilityAddTraits(.isHeader)
      if !note.oneLiner.isEmpty {
        Text(note.oneLiner)
          .font(.body)
      }
      FlowLayout(spacing: Spacing.s) {
        MetaChip(
          Text(note.recordedAt, format: .dateTime.weekday().day().month().hour().minute()),
          systemImage: "calendar")
        if let milliseconds = note.recording?.durationMilliseconds, milliseconds > 0 {
          MetaChip(
            Text(Duration.milliseconds(milliseconds), format: .time(pattern: .minuteSecond))
              .font(Typography.liveNumerals(.footnote)),
            systemImage: "stopwatch")
        }
        if note.isPartial {
          MetaChip(Text("Partial"), systemImage: "scissors")
        }
        if note.noticeGiven {
          MetaChip(Text("Start sound"), systemImage: "speaker.wave.2")
            .accessibilityLabel("Start sound played before recording")
        }
        if let pill = StatusPill(status: note.status) {
          StatusPillLabel(pill)
        }
      }
    }
    .padding(.top, Spacing.s)
  }

  @ViewBuilder private var eventAndSeries: some View {
    Section {
      if let event = note.calendarEvent {
        Label(eventTitle(event.title), systemImage: "calendar")
        if !event.attendees.isEmpty {
          Label(event.attendees.formatted(.list(type: .and)), systemImage: "person.2")
        }
      }
      if let series = note.series {
        Label(
          "Series: \(eventTitle(series.title))",
          systemImage: "rectangle.stack"
        )
        .badge(series.notes?.count ?? 1)
      }
    }
  }

  @ViewBuilder private var items: some View {
    ForEach(note.sections, id: \.heading) { section in
      Section {
        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
          Label {
            Text(line)
          } icon: {
            Image(systemName: "smallcircle.filled.circle")
              .font(.caption2)
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)
          }
        }
      } header: {
        Text(section.heading)
          .font(.headline)
          .foregroundStyle(Color.primary)
          .textCase(nil)
          .accessibilityAddTraits(.isHeader)
          .padding(.top, Spacing.s)
      }
    }
    if !note.flaggedMarks.isEmpty {
      Section {
        ForEach(Array(note.flaggedMarks.enumerated()), id: \.offset) { index, flag in
          FlaggedMarkRow(
            flag: flag, index: index, replay: replay(of: flag), note: note, player: player)
        }
      } header: {
        KindHeader(Text("Flagged"), systemImage: "flag.fill", tint: Palette.accent)
          .padding(.top, Spacing.s)
      }
    }
    ForEach(ItemKind.allCases, id: \.self) { kind in
      let items = note.orderedItems.filter { $0.kind == kind }
      if !items.isEmpty {
        Section {
          ForEach(items) { item in
            ItemRow(item: item, replay: replay(of: item), note: note, player: player)
          }
        } header: {
          KindHeader(Text(kind.heading()), systemImage: kind.systemImage, tint: kind.tint)
            .padding(.top, Spacing.s)
        }
      }
    }
    if note.status == .ready && note.orderedItems.isEmpty {
      Section { Text("Nothing to act on in this Recording.").foregroundStyle(.secondary) }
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

private struct ItemRow: View {
  let item: Item
  let replay: EvidenceReplay?
  let note: Note
  let player: RecordingPlayer
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.m) {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(item.text)
        // Side by side, or one under another at accessibility sizes, where
        // side by side breaks each into fragments.
        Group {
          if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.xxs) { facts }
          } else {
            HStack(spacing: Spacing.s) { facts }
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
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

extension ItemRow {
  /// Who, by when, and whether the Engine was unsure. An unknown owner says
  /// nothing, so it is left out.
  @ViewBuilder fileprivate var facts: some View {
    if let owner = item.owner.label {
      Label(owner, systemImage: "person")
    }
    if let due = item.due {
      Label(due.formatted(.dateTime.weekday().day().month()), systemImage: "calendar")
    }
    if item.confidence <= 0.5 {
      Label("Unsure", systemImage: "questionmark.circle")
    }
  }
}

private struct FlaggedMarkRow: View {
  let flag: FlaggedMark
  let index: Int
  let replay: EvidenceReplay?
  let note: Note
  let player: RecordingPlayer

  var body: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(flag.summary)
        Label(
          Duration.milliseconds(flag.markMilliseconds).formatted(.time(pattern: .minuteSecond)),
          systemImage: "flag.fill"
        )
        .font(Typography.liveNumerals(.caption))
        .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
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
  @Environment(\.correctWord) private var correctWord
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
        .font(Typography.liveNumerals(.caption))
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
          await correctWord(noteID: noteID, segmentID: segmentID, heard: heard, meant: meant)
        }
      }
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

/// Lays chips out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
  var spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rows = arrange(subviews, width: proposal.width ?? .infinity)
    let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
    let width = rows.map(\.width).max() ?? 0
    return CGSize(width: proposal.width ?? width, height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    var y = bounds.minY
    for row in arrange(subviews, width: bounds.width) {
      var x = bounds.minX
      for index in row.indices {
        let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        subviews[index].place(
          at: CGPoint(x: x, y: y),
          proposal: ProposedViewSize(width: size.width, height: size.height))
        x += size.width + spacing
      }
      y += row.height + spacing
    }
  }

  private struct Row {
    var indices: [Int] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
  }

  private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
    var rows: [Row] = []
    var current = Row()
    for index in subviews.indices {
      let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
      let widthWithItem =
        current.indices.isEmpty ? size.width : current.width + spacing + size.width
      if !current.indices.isEmpty && widthWithItem > width {
        rows.append(current)
        current = Row()
      }
      current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
      current.height = max(current.height, size.height)
      current.indices.append(index)
    }
    if !current.indices.isEmpty { rows.append(current) }
    return rows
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
