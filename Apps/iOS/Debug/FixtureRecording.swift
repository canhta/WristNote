#if DEBUG
  import AVFoundation
  import DestinationKit
  import EngineKit
  import EventKit
  import Foundation
  import NoteKit
  import PipelineKit
  import SwiftData
  import SwiftUI
  import TransferKit
  import os

  /// Debug toolbar action: runs a fixture Recording through the pipeline with a
  /// fake Engine, so the Note list can be checked without a Watch.
  struct FixtureRecordingButton: View {
    @Environment(\.modelContext) private var modelContext
    @State private var isRunning = false
    @State private var failed = false

    var body: some View {
      Button("Run Fixture Recording", systemImage: "waveform.badge.plus") {
        Task { await run() }
      }
      .disabled(isRunning)
      .alert("The fixture Recording failed", isPresented: $failed) {}
    }

    private func run() async {
      isRunning = true
      do {
        try await FixtureRecording.run(in: modelContext.container)
      } catch {
        failed = true
      }
      isRunning = false
    }
  }

  enum FixtureRecording {
    /// Launching with this argument runs one fixture Recording at start, for
    /// simulator checks without a tap:
    /// `xcrun simctl launch <device> com.canhta.wristnote -runFixtureRecording`.
    static let launchArgument = "-runFixtureRecording"
    /// With the fixture argument, also opens the newest Note for a screenshot.
    /// Opens the first Note on its Transcript tab.
    static var showsTranscript: Bool {
      ProcessInfo.processInfo.arguments.contains("-showTranscript")
    }

    static var opensFirstNote: Bool {
      ProcessInfo.processInfo.arguments.contains("-openFirstNote")
    }
    /// Makes the fixture Recording happen during a recurring "Design sync".
    static var usesFixtureCalendar: Bool {
      ProcessInfo.processInfo.arguments.contains("-fixtureCalendar")
    }

    static let chunkCount = 3
    static let chunkMilliseconds = 1_000

    /// Writes tone Chunks for a new Recording and delivers them out of order,
    /// with a duplicate, as WatchConnectivity might.
    static func run(in container: ModelContainer) async throws {
      let pipeline = NotePipeline(
        modelContainer: container,
        inbox: ChunkInbox(directory: try PhoneStorage.chunks()),
        audioDirectory: try PhoneStorage.audio(),
        engine: { FixtureEngine() },
        destinations: [
          RemindersDestination(store: EventKitReminderStore(), settings: RemindersSettings())
        ],
        retention: { AudioRetention.stored() },
        rules: { Rule.stored() },
        calendar: { usesFixtureCalendar ? FixtureCalendar() : nil }
      )
      let chunks = try writeChunks(noteID: UUID())
      for index in [2, 0, 0, 1] {
        try await pipeline.receive(chunks[index])
      }
    }

    private static func writeChunks(noteID: UUID) throws -> [Chunk] {
      let folder = FileManager.default.temporaryDirectory
        .appending(path: "FixtureChunks-\(noteID.uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      return try (0..<chunkCount).map { sequence in
        let file = folder.appending(path: "\(sequence).m4a")
        try writeTone(to: file)
        return Chunk(
          metadata: ChunkMetadata(
            recording: RecordingStart(noteID: noteID, mode: .auto, noticeGiven: true),
            sequence: sequence, startMilliseconds: sequence * chunkMilliseconds,
            durationMilliseconds: chunkMilliseconds, isFinal: sequence == chunkCount - 1,
            marks: sequence == 0 ? [500] : []),
          file: file
        )
      }
    }

    private static func writeTone(to url: URL) throws {
      let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 16_000,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
      ]
      let file = try AVAudioFile(forWriting: url, settings: settings)
      let format = file.processingFormat
      let frames = AVAudioFrameCount(format.sampleRate * Double(chunkMilliseconds) / 1000)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
        let samples = buffer.floatChannelData?[0]
      else { throw CocoaError(.fileWriteUnknown) }
      buffer.frameLength = frames
      for frame in 0..<Int(frames) {
        samples[frame] = Float(sin(2 * Double.pi * 440 * Double(frame) / format.sampleRate)) * 0.2
      }
      try file.write(from: buffer)
    }
  }

  /// A calendar holding one recurring event around now.
  struct FixtureCalendar: CalendarSource {
    func requestAccess() async throws -> Bool { true }

    func events(from start: Date, to end: Date) async -> [CalendarEvent] {
      [
        CalendarEvent(
          title: "Design sync", start: start.addingTimeInterval(-600),
          end: end.addingTimeInterval(1_200), isAllDay: false,
          attendees: ["Lan Nguyen", "Sam Ortiz"], seriesID: "fixture-design-sync")
      ]
    }
  }

  /// A fake Engine returning a fixed memo draft.
  struct FixtureEngine: Engine {
    let takesTemplate = true

    func answer(_ input: QuestionInput) async throws -> AnswerResult {
      AnswerResult(
        draft: AnswerDraft(
          text: input.segments.first?.text ?? "", isInTranscript: true,
          segmentIDs: input.segments.prefix(1).map(\.id)),
        usage: .none
      )
    }

    /// The same Note from a transcript in hand: a re-write keeps the
    /// fixture's Items, citing the first Segment of the transcript.
    func extractNote(from transcript: [Segment], input: EngineInput) async throws
      -> EngineResult
    {
      let made = try await makeNote(from: input)
      let draft = made.draft
      return EngineResult(
        draft: NoteDraft(
          title: draft.title, oneLiner: draft.oneLiner, mode: draft.mode, items: draft.items,
          segments: transcript.isEmpty ? draft.segments : transcript, flags: draft.flags,
          sections: input.template.sections.map {
            NoteSection(heading: $0.heading, text: "- \(draft.oneLiner)")
          }),
        usage: .none)
    }

    private func pick(_ english: String, _ vietnamese: String) -> String {
      FixtureLanguage.pick(english, vietnamese)
    }

    func makeNote(from input: EngineInput) async throws -> EngineResult {
      let segment = Segment(
        id: 0,
        startMilliseconds: 0,
        durationMilliseconds: input.durationMilliseconds,
        text: pick(
          "I'll send Lan the revised deck before Friday's design review.",
          "Tôi sẽ gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế thứ Sáu.")
      )
      func item(
        _ kind: ItemKind, _ text: String, _ wristText: String, owner: Owner,
        due: SpokenDate? = nil
      ) -> DraftItem {
        DraftItem(
          kind: kind, text: text, wristText: wristText, owner: owner, due: due, confidence: 0.9,
          evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0), quote: text)
      }
      let friday = SpokenDate.daysAfterRecording(4)
      let items = [
        item(
          .commitment,
          pick(
            "Send Lan the revised deck before Friday's design review.",
            "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế thứ Sáu."),
          pick("Send Lan the revised deck", "Gửi Lan bản đã sửa"), owner: .me, due: friday),
        item(
          .commitment, pick("Book the review room.", "Đặt phòng cho buổi xem xét."),
          pick("Book the review room", "Đặt phòng xem xét"), owner: .me),
        item(
          .ask,
          pick(
            "Minh asked for the Q1 budget numbers by Thursday.",
            "Minh xin số liệu ngân sách quý một trước thứ Năm."),
          pick("Budget numbers for Minh", "Số liệu ngân sách cho Minh"), owner: .named("Minh")),
        item(
          .followUp,
          pick(
            "Waiting on Hoa to confirm the meeting room.", "Đang chờ Hoa xác nhận phòng họp."),
          pick("Hoa confirms the room", "Hoa xác nhận phòng"), owner: .named("Hoa")),
        item(
          .decision, pick("The launch moves to May.", "Ra mắt dời sang tháng Năm."),
          pick("Launch moves to May", "Ra mắt dời sang tháng Năm"), owner: .others),
        item(
          .keyPoint,
          pick("The deck needs the new pricing slide.", "Bản trình bày cần trang giá mới."),
          pick("New pricing slide", "Trang giá mới"), owner: .unknown),
      ]
      return EngineResult(
        draft: NoteDraft(
          title: pick("Revised deck for Lan", "Bản trình bày đã sửa cho Lan"),
          oneLiner: pick(
            "Send Lan the revised deck before the design review.",
            "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế."),
          mode: .memo,
          items: items,
          segments: [segment],
          flags: input.marks.map {
            DraftFlag(
              markIndex: $0.index,
              summary: pick(
                "Lan's deck is due before the design review.",
                "Bản trình bày của Lan đến hạn trước buổi xem xét thiết kế."))
          }
        ),
        usage: Usage(audioSeconds: Double(input.durationMilliseconds) / 1000, tokensByModel: [:])
      )
    }
  }

  /// Launching with `-printReminders` prints every reminder WristNote can read
  /// back, to check what the Reminders Destination created on a simulator.
  enum RemindersReadback {
    static let launchArgument = "-printReminders"

    static func printAll() async {
      let store = EKEventStore()
      let reminders = await withCheckedContinuation { continuation in
        store.fetchReminders(matching: store.predicateForReminders(in: nil)) {
          continuation.resume(returning: ($0 ?? []).map(Line.init))
        }
      }
      let logger = Logger(category: "RemindersReadback")
      for line in reminders { logger.notice("\(line.text, privacy: .public)") }
      logger.notice("Reminders read back: \(reminders.count)")
    }

    private struct Line: Sendable {
      let text: String

      init(_ reminder: EKReminder) {
        let due = reminder.dueDateComponents.map {
          "\($0.year ?? 0)-\($0.month ?? 0)-\($0.day ?? 0)"
        }
        // The title is Note content, so only its length is logged.
        text =
          "reminder list=\(reminder.calendar.title) titleLength=\((reminder.title ?? "").count) due=\(due ?? "none") url=\(reminder.url?.absoluteString ?? "none")"
      }
    }
  }
#endif
