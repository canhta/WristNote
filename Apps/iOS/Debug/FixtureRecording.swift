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
  import Synchronization
  import TransferKit
  import UserNotifications
  import os

  /// What debug launches swap in the app's one pipeline: the Engine, the
  /// calendar and the notifier. Nil keeps the app's own.
  enum FixtureSwaps {
    static func engine() -> (any Engine)? {
      if RefusingEngine.isAsked { return RefusingEngine() }
      return FixtureRecording.usesFixtureEngine.withLock { $0 } ? FixtureEngine() : nil
    }

    static func calendar() -> (any CalendarSource)? {
      FixtureRecording.usesFixtureCalendar ? FixtureCalendar() : nil
    }

    static func notifier() -> (any NoteNotifier)? {
      FixtureRecording.notificationDelay.map(FixtureRecording.DelayedNotifier.init)
    }
  }

  /// Debug toolbar action: runs a fixture Recording through the app's
  /// pipeline with a fake Engine, so the Note list can be checked without a
  /// Watch.
  struct FixtureRecordingButton: View {
    @Environment(\.noteCommands) private var commands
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
        try await FixtureRecording.run(with: commands)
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
    /// Whether the app's pipeline makes Notes with `FixtureEngine`: from
    /// launch with the argument, or from the first fixture Recording on.
    static let usesFixtureEngine = Mutex(
      ProcessInfo.processInfo.arguments.contains(launchArgument))
    /// With the fixture argument, also opens the newest Note for a screenshot.
    /// Opens the first Note on its Transcript tab.
    static var showsTranscript: Bool {
      ProcessInfo.processInfo.arguments.contains("-showTranscript")
    }

    /// Shows the Run Fixture Recording button in the Notes toolbar.
    static var showsButton: Bool {
      ProcessInfo.processInfo.arguments.contains("-fixtureButton")
    }

    static var opensFirstNote: Bool {
      ProcessInfo.processInfo.arguments.contains("-openFirstNote")
    }
    /// Opens the Note scrolled to its end, for a screenshot of its Details.
    static var scrollsToEnd: Bool {
      ProcessInfo.processInfo.arguments.contains("-scrollToEnd")
    }
    /// Opens the Add to Reminders sheet on the Note.
    static var addsToReminders: Bool {
      ProcessInfo.processInfo.arguments.contains("-addToReminders")
    }
    /// Opens Correct a Word from the Note's Transcript.
    static var correctsAWord: Bool {
      ProcessInfo.processInfo.arguments.contains("-correctWord")
    }
    /// Ticks the fixture's second to-do off once the Note is made.
    static var ticksAToDo: Bool {
      ProcessInfo.processInfo.arguments.contains("-tickToDo")
    }
    /// Posts the Note's notification this many seconds later, so it arrives
    /// with the app in the background: `-notifyIn 8`.
    static var notificationDelay: TimeInterval? {
      let arguments = ProcessInfo.processInfo.arguments
      guard let index = arguments.firstIndex(of: "-notifyIn"), index + 1 < arguments.count else {
        return nil
      }
      return TimeInterval(arguments[index + 1])
    }
    /// Makes the fixture Recording happen during a recurring "Design sync".
    static var usesFixtureCalendar: Bool {
      ProcessInfo.processInfo.arguments.contains("-fixtureCalendar")
    }

    /// A minute and a half in three Chunks, long enough for the Items to cite
    /// moments spread through it.
    static let chunkCount = 3
    static let chunkMilliseconds = 30_000
    /// The Wearer's Mark, while saying when Lan's deck is due.
    static let markMilliseconds = 6_000

    /// Posts the pipeline's notifications after `notificationDelay`.
    struct DelayedNotifier: NoteNotifier {
      let seconds: TimeInterval

      func post(_ notification: NoteNotificationContent) async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
          .alert, .sound,
        ])
        let posted = notification.request
        try? await UNUserNotificationCenter.current().add(
          UNNotificationRequest(
            identifier: posted.identifier, content: posted.content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
      }

      func remove(_ identifiers: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
          withIdentifiers: identifiers)
      }
    }

    /// Writes tone Chunks for a new Recording and delivers them to the app's
    /// pipeline out of order, with a duplicate, as WatchConnectivity might.
    /// From here on the pipeline makes Notes with `FixtureEngine`.
    static func run(with commands: NoteCommands) async throws {
      usesFixtureEngine.withLock { $0 = true }
      let noteID = UUID()
      let chunks = try writeChunks(noteID: noteID)
      defer { try? FileManager.default.removeItem(at: chunks[0].file.deletingLastPathComponent()) }
      for index in [2, 0, 0, 1] {
        try await commands.receive(chunks[index])
      }
      if ticksAToDo {
        await commands.markDone(true, item: 1, ofNote: noteID)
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
            marks: (sequence * chunkMilliseconds..<(sequence + 1) * chunkMilliseconds)
              .contains(markMilliseconds) ? [markMilliseconds] : []),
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
          segments: transcript.isEmpty ? draft.segments : transcript, flags: draft.flags),
        usage: .none)
    }

    /// Each section the Template asks for, holding the fixture's first Item.
    func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
      let line = "- \(input.items.first?.text ?? input.oneLiner)"
      return SectionsResult(
        sections: input.template.limited().sections.map {
          NoteSection(heading: $0.heading, text: line)
        },
        usage: .none)
    }

    private func pick(_ english: String, _ vietnamese: String) -> String {
      FixtureLanguage.pick(english, vietnamese)
    }

    func makeNote(from input: EngineInput) async throws -> EngineResult {
      // What was said, one Segment per Item, spread through the Recording.
      let said: [(start: Int, duration: Int, text: String)] = [
        (
          4_000, 8_000,
          pick(
            "I'll send Lan the revised deck before Friday's design review.",
            "Tôi sẽ gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế thứ Sáu.")
        ),
        (
          14_000, 6_000,
          pick("I also need to book the review room.", "Tôi cũng cần đặt phòng cho buổi xem xét.")
        ),
        (
          23_000, 9_000,
          pick(
            "Minh asked for the Q1 budget numbers by Thursday.",
            "Minh xin số liệu ngân sách quý một trước thứ Năm.")
        ),
        (
          36_000, 7_000,
          pick(
            "I'm waiting on Hoa to confirm the meeting room.",
            "Tôi đang chờ Hoa xác nhận phòng họp.")
        ),
        (
          47_000, 8_000,
          pick(
            "We decided the launch moves to May.", "Chúng tôi quyết định dời ra mắt sang tháng Năm."
          )
        ),
        (
          62_000, 10_000,
          pick("The deck needs the new pricing slide.", "Bản trình bày cần thêm trang giá mới.")
        ),
      ]
      let segments = said.enumerated()
        .map { index, line in
          Segment(
            id: index, startMilliseconds: line.start,
            durationMilliseconds: min(line.duration, input.durationMilliseconds - line.start),
            text: line.text)
        }
        .filter { $0.durationMilliseconds > 0 }
      func item(
        _ kind: ItemKind, _ text: String, _ wristText: String, title: String = "",
        details: String = "", owner: Owner, due: SpokenDate? = nil, at time: SpokenTime? = nil,
        priority: ItemPriority? = nil, segment: Int
      ) -> DraftItem {
        let cited = segments.indices.contains(segment) ? segment : 0
        return DraftItem(
          kind: kind, text: text, title: title, details: details, wristText: wristText,
          owner: owner, due: due, dueTime: time, priority: priority, confidence: 0.9,
          evidence: Evidence(
            segmentIDs: [cited],
            timestampMilliseconds: segments.isEmpty ? 0 : segments[cited].startMilliseconds),
          quote: text)
      }
      let friday = SpokenDate.daysAfterRecording(4)
      let items = [
        item(
          .commitment,
          pick(
            "Send Lan the revised deck before Friday's design review.",
            "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế thứ Sáu."),
          pick("Send Lan the revised deck", "Gửi Lan bản đã sửa"),
          title: pick("Send Lan the revised deck", "Gửi Lan bản trình bày đã sửa"),
          details: pick(
            "Lan needs it before Friday's design review; include the new pricing slide.",
            "Lan cần trước buổi xem xét thiết kế thứ Sáu; thêm trang giá mới."),
          owner: .me, due: friday, at: SpokenTime(hour: 15, minute: 0), priority: .high,
          segment: 0),
        item(
          .task, pick("Book the review room.", "Đặt phòng cho buổi xem xét."),
          pick("Book the review room", "Đặt phòng xem xét"),
          title: pick("Book the review room", "Đặt phòng xem xét"), owner: .me, segment: 1),
        item(
          .ask,
          pick(
            "Minh asked for the Q1 budget numbers by Thursday.",
            "Minh xin số liệu ngân sách quý một trước thứ Năm."),
          pick("Budget numbers for Minh", "Số liệu ngân sách cho Minh"),
          title: pick("Send Minh the Q1 budget numbers", "Gửi Minh số liệu ngân sách quý một"),
          details: pick("Minh asked for them.", "Minh là người yêu cầu."),
          owner: .me, due: .daysAfterRecording(3), segment: 2),
        item(
          .followUp,
          pick(
            "Waiting on Hoa to confirm the meeting room.", "Đang chờ Hoa xác nhận phòng họp."),
          pick("Hoa confirms the room", "Hoa xác nhận phòng"), owner: .named("Hoa"), segment: 3),
        item(
          .decision, pick("The launch moves to May.", "Ra mắt dời sang tháng Năm."),
          pick("Launch moves to May", "Ra mắt dời sang tháng Năm"), owner: .others, segment: 4),
        item(
          .keyPoint,
          pick("The deck needs the new pricing slide.", "Bản trình bày cần trang giá mới."),
          pick("New pricing slide", "Trang giá mới"), owner: .unknown, segment: 5),
        item(
          .commitment,
          pick("I'll share the pricing slide with Minh.", "Tôi sẽ gửi Minh trang giá."),
          pick("Share the pricing slide", "Gửi trang giá"),
          title: pick("Share the pricing slide with Minh", "Gửi Minh trang giá"),
          owner: .me, due: .daysAfterRecording(2), priority: .medium, segment: 5),
      ]
      return EngineResult(
        draft: NoteDraft(
          title: pick("Revised deck for Lan", "Bản trình bày đã sửa cho Lan"),
          oneLiner: pick(
            "Send Lan the revised deck before the design review.",
            "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế."),
          mode: .memo,
          items: items,
          segments: segments,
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
