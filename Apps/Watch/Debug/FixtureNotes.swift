#if DEBUG
  import Foundation
  import NoteKit
  import TransferKit

  /// The simulator cannot run `transferUserInfo`, so launching with
  /// `-seedFixtureNotes` stores Notes as if the iPhone had sent them:
  /// `xcrun simctl launch <device> com.canhta.wristnote.watchkitapp -seedFixtureNotes`.
  enum FixtureNotes {
    static let launchArgument = "-seedFixtureNotes"
    /// With the seed argument, also opens a Note for a screenshot:
    /// `-openFirstNote` the newest, `-openNoteAt <n>` the nth in Recent.
    static var openedNoteIndex: Int? {
      let arguments = ProcessInfo.processInfo.arguments
      if let flag = arguments.firstIndex(of: "-openNoteAt"), arguments.indices.contains(flag + 1) {
        return Int(arguments[flag + 1])
      }
      return arguments.contains("-openFirstNote") ? 0 : nil
    }

    /// With the opened Note, shows the page of what the Wearer acts on.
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
      if ProcessInfo.processInfo.arguments.contains("-edgeFixtureNotes") {
        notes.received(edgeNote)
      }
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

    /// `-edgeFixtureNotes`: the newest Note has the longest title the
    /// screens must hold and eight Items across kinds.
    static var edgeNote: WatchNote {
      WatchNote(
        noteID: UUID(), recordedAt: .now.addingTimeInterval(-30),
        title: pick(
          "Quarterly review with the sales team and partners about next year's budget",
          "Buổi tổng kết quý bốn với phòng kinh doanh và các đối tác về ngân sách năm sau"),
        oneLiner: pick(
          "Eight things came out of it, two of them yours.",
          "Có tám việc được nêu ra, hai việc là của bạn."),
        mode: .meeting, isPartial: false,
        items: [
          item(
            .commitment, pick("Send the budget draft to Minh.", "Gửi bản nháp ngân sách cho Minh."),
            pick("Budget draft to Minh", "Nháp ngân sách cho Minh"), at: 5_000),
          item(
            .commitment,
            pick("Book the venue for the offsite.", "Đặt địa điểm cho buổi họp ngoài."),
            pick("Book the offsite venue", "Đặt địa điểm họp ngoài"), at: 9_000),
          item(
            .task, pick("Update the pipeline sheet.", "Cập nhật bảng theo dõi khách hàng."),
            pick("Update the pipeline sheet", "Cập nhật bảng khách hàng"), at: 14_000),
          item(
            .ask, pick("Lan asked for last year's figures.", "Lan xin số liệu năm ngoái."),
            pick("Last year's figures for Lan", "Số liệu năm ngoái cho Lan"),
            owner: .named("Lan"), at: 20_000),
          item(
            .followUp, pick("Waiting on legal to approve.", "Đang chờ pháp chế duyệt."),
            pick("Legal approves", "Pháp chế duyệt"), owner: .others, at: 26_000),
          item(
            .decision, pick("Hiring freezes until March.", "Tạm dừng tuyển dụng đến tháng Ba."),
            pick("Hiring freeze to March", "Dừng tuyển đến tháng Ba"), owner: .others,
            at: 31_000),
          item(
            .keyPoint, pick("Sales grew twelve percent.", "Doanh số tăng mười hai phần trăm."),
            pick("Sales up 12%", "Doanh số tăng 12%"), owner: .others, at: 40_000),
          item(
            .openQuestion,
            pick("Who owns the partner channel?", "Ai phụ trách kênh đối tác?"),
            pick("Who owns partners?", "Ai phụ trách đối tác?"), owner: .others, at: 52_000),
        ])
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
