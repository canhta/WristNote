import DestinationKit
import NoteKit
import SwiftUI

/// One Note: title and one-liner, then either its Items by kind, Commitments
/// first, or its full transcript.
struct NoteDetailView: View {
  let note: Note
  let player: RecordingPlayer
  @Environment(\.retryNote) private var retryNote
  @State private var tab = Tab.note

  enum Tab: Hashable {
    case note
    case transcript
  }

  static let sections = ItemKind.allCases.map { ($0, $0.heading) }

  private var canReplay: Bool { note.recording?.hasAudio == true }

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          Text(note.title.isEmpty ? "Untitled Note" : note.title)
            .font(.title2.bold())
          if !note.oneLiner.isEmpty {
            Text(note.oneLiner)
          }
          HStack(spacing: 6) {
            Text(note.createdAt, format: .dateTime.weekday().day().month().hour().minute())
            Text("·")
            Text(note.status.label)
            if note.isPartial { Text("· Partial") }
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
          if note.noticeGiven {
            Label("Start sound played before recording", systemImage: "speaker.wave.2")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
        if !note.segments.isEmpty {
          Picker("Show", selection: $tab) {
            Text("Note").tag(Tab.note)
            Text("Transcript").tag(Tab.transcript)
          }
          .pickerStyle(.segmented)
        }
      }
      if note.calendarEvent != nil || note.series != nil {
        eventAndSeries
      }
      switch tab {
      case .note: items
      case .transcript: transcript
      }
      if let problem = player.problem {
        Section { Text(problem).foregroundStyle(.secondary) }
      }
      if !note.deliveries.isEmpty {
        Section("Delivered To") {
          ForEach(note.deliveries, id: \.destination) { record in
            Label(
              record.destinationName,
              systemImage: record.succeeded ? "checkmark.circle" : "exclamationmark.triangle"
            )
            .badge(record.succeeded ? "Delivered" : "Failed")
          }
        }
      }
      if note.status == .queued {
        Section {
          if let retryAt = note.retryAt {
            Text(
              "No connection to OpenAI. Trying again \(retryAt, format: .relative(presentation: .named))."
            )
            .foregroundStyle(.secondary)
          } else {
            Text("Waiting for an Engine. Add your OpenAI key to turn this Recording into a Note.")
              .foregroundStyle(.secondary)
          }
        }
      }
      if note.status == .failed {
        Section {
          Text("This Recording could not be turned into a Note. The audio is still on this iPhone.")
            .foregroundStyle(.secondary)
          Button("Retry", systemImage: "arrow.clockwise") {
            let noteID = note.id
            Task { await retryNote(noteID) }
          }
        }
      }
    }
    .navigationTitle(note.mode == .auto ? "Note" : note.mode.rawValue.capitalized)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if note.status == .ready {
        ToolbarItem(placement: .topBarTrailing) {
          ShareLink(
            item: ShareText.format(Delivery(note)),
            subject: Text(note.title.isEmpty ? "Untitled Note" : note.title)
          )
        }
      }
    }
    .onDisappear { player.stop() }
    #if DEBUG
      .task { if FixtureRecording.showsTranscript { tab = .transcript } }
    #endif
  }

  @ViewBuilder private var eventAndSeries: some View {
    Section {
      if let event = note.calendarEvent {
        Label(event.title.isEmpty ? "Untitled event" : event.title, systemImage: "calendar")
        if !event.attendees.isEmpty {
          Label(event.attendees.formatted(.list(type: .and)), systemImage: "person.2")
        }
      }
      if let series = note.series {
        Label(
          "Series: \(series.title.isEmpty ? "Untitled event" : series.title)",
          systemImage: "rectangle.stack"
        )
        .badge(series.notes?.count ?? 1)
      }
    }
  }

  @ViewBuilder private var items: some View {
    if !note.flaggedMarks.isEmpty {
      Section("Flagged") {
        ForEach(Array(note.flaggedMarks.enumerated()), id: \.offset) { index, flag in
          FlaggedMarkRow(
            flag: flag, index: index, replay: replay(of: flag), note: note, player: player)
        }
      }
    }
    ForEach(Self.sections, id: \.0) { kind, heading in
      let items = note.orderedItems.filter { $0.kind == kind }
      if !items.isEmpty {
        Section(heading) {
          ForEach(items) { item in
            ItemRow(item: item, replay: replay(of: item), note: note, player: player)
          }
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

  var body: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 4) {
        Text(item.text)
        HStack(spacing: 8) {
          Label(item.owner.label, systemImage: "person")
          if let due = item.due {
            Label(due.formatted(.dateTime.weekday().day().month()), systemImage: "calendar")
          }
          if item.confidence <= 0.5 {
            Label("Unsure", systemImage: "questionmark.circle")
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      if let replay {
        let playback = RecordingPlayer.Playback.evidence(note.id, item: item.position)
        let isPlaying = player.playing == playback
        Button(
          isPlaying ? "Stop" : "Play Evidence",
          systemImage: isPlaying ? "stop.circle" : "play.circle"
        ) {
          player.toggle(playback, of: note, replay: replay)
        }
        .labelStyle(.iconOnly)
        .font(.title2)
        .buttonStyle(.borderless)
      }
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
      VStack(alignment: .leading, spacing: 4) {
        Text(flag.summary)
        Label(
          Duration.milliseconds(flag.markMilliseconds).formatted(.time(pattern: .minuteSecond)),
          systemImage: "flag.fill"
        )
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      if let replay {
        let playback = RecordingPlayer.Playback.flag(note.id, index: index)
        let isPlaying = player.playing == playback
        Button(
          isPlaying ? "Stop" : "Play Evidence",
          systemImage: isPlaying ? "stop.circle" : "play.circle"
        ) {
          player.toggle(playback, of: note, replay: replay)
        }
        .labelStyle(.iconOnly)
        .font(.title2)
        .buttonStyle(.borderless)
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
    VStack(alignment: .leading, spacing: 4) {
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
        .font(.caption.monospacedDigit())
      }
      .buttonStyle(.borderless)
      .disabled(!canReplay)
      .accessibilityLabel(isPlaying ? "Stop" : "Play from here")
      Text(segment.text.isEmpty ? "No words heard." : segment.text)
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
  var label: String {
    switch self {
    case .me: "Me"
    case .others: "Others"
    case .named(let name): name
    case .unknown: "Unknown"
    }
  }
}

extension DeliveryRecord {
  /// The Destination's name as the Wearer knows it.
  var destinationName: String {
    switch DestinationID(destination) {
    case .reminders: "Reminders"
    case .watch: "Apple Watch"
    default: destination
    }
  }
}
