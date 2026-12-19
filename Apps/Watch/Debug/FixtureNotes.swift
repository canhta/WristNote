#if DEBUG
  import Foundation
  import NoteKit

  /// The simulator cannot run `transferUserInfo`, so launching with
  /// `-seedFixtureNotes` stores Notes as if the iPhone had sent them:
  /// `xcrun simctl launch <device> com.canhta.wristnote.watchkitapp -seedFixtureNotes`.
  enum FixtureNotes {
    static let launchArgument = "-seedFixtureNotes"
    /// With the seed argument, also opens the newest Note for a screenshot.
    static var opensFirstNote: Bool {
      ProcessInfo.processInfo.arguments.contains("-openFirstNote")
    }

    /// With the opened Note, shows its Commitments page.
    static var showsCommitments: Bool {
      ProcessInfo.processInfo.arguments.contains("-showCommitments")
    }

    /// Starts the home screen scrolled down to the Recent Notes.
    static var scrollsToRecent: Bool {
      ProcessInfo.processInfo.arguments.contains("-scrollToRecent")
    }

    @MainActor static func seedIfAsked(into notes: WatchNotes) {
      guard ProcessInfo.processInfo.arguments.contains(launchArgument) else { return }
      for summary in summaries { notes.received(summary) }
      if ProcessInfo.processInfo.arguments.contains("-seedFailedNote") {
        notes.received(
          WatchNote(
            noteID: UUID(), recordedAt: .now, title: "", oneLiner: "", mode: .memo, items: [],
            status: .failed))
      }
    }

    static func item(
      _ kind: ItemKind, _ text: String, _ wristText: String, owner: Owner = .me, due: Date? = nil,
      at milliseconds: Int, isDone: Bool = false
    ) -> ItemContent {
      ItemContent(
        kind: kind, text: text, wristText: wristText, owner: owner, due: due, confidence: 0.9,
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: milliseconds), isDone: isDone)
    }

    private static func pick(_ english: String, _ vietnamese: String) -> String {
      FixtureLanguage.pick(english, vietnamese)
    }

    static var summaries: [WatchNote] {
      let now = Date.now
      return [
        WatchNote(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-60),
          title: pick("Deck for Lan", "Bản trình bày cho Lan"),
          oneLiner: pick(
            "Send Lan the revised deck by Friday; Minh wants the budget numbers.",
            "Gửi Lan bản trình bày đã sửa trước thứ Sáu; Minh cần số liệu ngân sách."),
          mode: .memo, isPartial: true,
          items: [
            item(
              .commitment,
              pick(
                "Send Lan the revised deck before Friday's design review.",
                "Gửi Lan bản trình bày đã sửa trước buổi xem xét thiết kế thứ Sáu."),
              pick("Send Lan the revised deck", "Gửi Lan bản đã sửa"),
              due: now.addingTimeInterval(4 * 86_400), at: 4_000),
            item(
              .commitment, pick("Book the review room.", "Đặt phòng cho buổi xem xét."),
              pick("Book the review room", "Đặt phòng xem xét"), at: 14_000, isDone: true),
            item(
              .ask,
              pick(
                "Minh asked for the Q1 budget numbers by Thursday.",
                "Minh xin số liệu ngân sách quý một trước thứ Năm."),
              pick("Budget numbers for Minh", "Số liệu ngân sách cho Minh"),
              owner: .named("Minh"), at: 23_000),
            item(
              .followUp,
              pick(
                "Waiting on Hoa to confirm the meeting room.", "Đang chờ Hoa xác nhận phòng họp."),
              pick("Hoa confirms the room", "Hoa xác nhận phòng"), owner: .named("Hoa"),
              at: 36_000),
            item(
              .decision, pick("The launch moves to May.", "Ra mắt dời sang tháng Năm."),
              pick("Launch moves to May", "Ra mắt dời sang tháng Năm"), owner: .others,
              at: 47_000),
          ],
          flaggedMarks: [
            FlaggedMark(
              summary: pick(
                "Lan's deck is due before the design review.",
                "Bản trình bày của Lan đến hạn trước buổi xem xét thiết kế."),
              evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 10_000))
          ]),
        WatchNote(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-3_600),
          title: pick("Groceries and pharmacy", "Đi chợ và hiệu thuốc"),
          oneLiner: pick(
            "Pick up medicine and milk on the way home.", "Mua thuốc và sữa trên đường về nhà."),
          mode: .memo, isPartial: false,
          items: [
            item(
              .commitment,
              pick(
                "Pick up the prescription at the pharmacy.", "Lấy thuốc theo đơn ở hiệu thuốc."),
              pick("Pick up the prescription", "Lấy thuốc theo đơn"), at: 3_000)
          ]),
        WatchNote(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-7_200),
          title: pick("Idea: wrist summaries", "Ý tưởng: tóm tắt trên cổ tay"),
          oneLiner: pick(
            "Show Commitments first on the Watch.", "Hiện các cam kết trước trên Apple Watch."),
          mode: .memo, isPartial: false, items: []),
        WatchNote(
          noteID: UUID(), recordedAt: now.addingTimeInterval(-86_400),
          title: pick("Older Note", "Ghi chú cũ hơn"),
          oneLiner: pick(
            "Not among the three most recent.", "Không nằm trong ba ghi chú gần nhất."),
          mode: .memo,
          isPartial: false,
          items: []),
      ]
    }
  }
#endif
