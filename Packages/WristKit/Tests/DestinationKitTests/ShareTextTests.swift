import Foundation
import NoteKit
import Testing

@testable import DestinationKit

@Suite struct ShareTextTests {
  static let utc = TimeZone(identifier: "UTC") ?? .gmt
  static let english = Locale(identifier: "en_US")

  func item(_ kind: ItemKind, _ text: String, due: Date? = nil) -> ItemContent {
    ItemContent(
      kind: kind, text: text, wristText: text, owner: .me, due: due, confidence: 0.9,
      evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
  }

  func text(
    for items: [ItemContent], flaggedMarks: [FlaggedMark] = [], title: String = "Deck for Lan",
    locale: Locale = ShareTextTests.english
  ) -> String {
    let recordedAt = Date(timeIntervalSince1970: 1_797_235_200)
    let shared = ShareText.format(
      Delivery(
        noteID: UUID(), recordedAt: recordedAt, title: title,
        oneLiner: "Send Lan the deck by Friday.", mode: .memo, isPartial: false, items: items,
        flaggedMarks: flaggedMarks),
      locale: locale, timeZone: Self.utc)
    return shared.replacingOccurrences(of: "\u{202F}", with: " ")
  }

  @Test func aNoteIsSharedAsTitleSummaryAndItsItemsUnderTheirHeadings() throws {
    let friday = Date(timeIntervalSince1970: 1_797_552_000)
    let shared = text(
      for: [
        item(.keyPoint, "Launch moves to May."),
        item(.commitment, "Send Lan the deck.", due: friday),
        item(.commitment, "Book the room."),
        item(.ask, "Minh wants the budget numbers."),
      ])

    #expect(
      shared == """
        Deck for Lan
        Send Lan the deck by Friday.
        Recorded Mon, Dec 14, 2026 at 8:00 AM

        Commitments
        - [ ] Send Lan the deck. — due Fri, Dec 18
        - [ ] Book the room.

        Asks
        - [ ] Minh wants the budget numbers.

        Key Points
        • Launch moves to May.
        """)
  }

  @Test func toDosAreAMarkdownChecklistWithTheirDueTimeAndDetailsIndented() throws {
    let thursdayAtThree = Date(timeIntervalSince1970: 1_797_519_600)
    let deck = ItemContent(
      kind: .task, text: "I need to send Lan the revised deck.", title: "Send Lan the revised deck",
      details: "Lan needs it before Friday's design review.\nInclude the pricing slide.",
      wristText: "Send Lan the deck", owner: .me, due: thursdayAtThree, dueHasTime: true,
      confidence: 0.9, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
    var room = item(.commitment, "Book the room.")
    room.isDone = true

    let shared = text(for: [deck, room, item(.followUp, "Huy sends the numbers.")])

    #expect(
      shared.hasSuffix(
        """
        Commitments
        - [x] Book the room.

        Follow-ups
        • Huy sends the numbers.

        Tasks
        - [ ] Send Lan the revised deck — due Thu, Dec 17 at 3:00 PM
          Lan needs it before Friday's design review.
          Include the pricing slide.
        """))
  }

  @Test func aNoteWithoutItemsOrTitleStillSharesWhatItHas() {
    let shared = text(for: [], title: "")

    #expect(
      shared == """
        Untitled Note
        Send Lan the deck by Friday.
        Recorded Mon, Dec 14, 2026 at 8:00 AM
        """)
  }

  @Test func flaggedMarksAreSharedAsTheirSummariesBeforeTheItems() {
    let shared = text(
      for: [item(.commitment, "Send Lan the deck.")],
      flaggedMarks: [
        FlaggedMark(
          summary: "Pricing was the open question.",
          evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 10_000)),
        FlaggedMark(
          summary: "Budget is frozen.",
          evidence: Evidence(segmentIDs: [2], timestampMilliseconds: 215_000)),
      ])

    #expect(
      shared == """
        Deck for Lan
        Send Lan the deck by Friday.
        Recorded Mon, Dec 14, 2026 at 8:00 AM

        Flagged
        • Pricing was the open question.
        • Budget is frozen.

        Commitments
        - [ ] Send Lan the deck.
        """)
  }

  @Test func aNoteIsSharedInVietnameseWithItsHeadingsDatesAndWords() {
    let friday = Date(timeIntervalSince1970: 1_797_552_000)
    let shared = text(
      for: [
        item(.commitment, "Gửi Lan bản trình bày.", due: friday),
        item(.keyPoint, "Ra mắt dời sang tháng Năm."),
      ],
      flaggedMarks: [
        FlaggedMark(
          summary: "Ngân sách đang bị đóng băng.",
          evidence: Evidence(segmentIDs: [2], timestampMilliseconds: 215_000))
      ], title: "", locale: Locale(identifier: "vi"))

    #expect(shared.hasPrefix("Ghi chú chưa có tiêu đề\nSend Lan the deck by Friday.\nGhi âm lúc "))
    #expect(shared.contains("\n\nĐã đánh dấu\n• Ngân sách đang bị đóng băng."))
    #expect(shared.contains("\n\nCam kết\n- [ ] Gửi Lan bản trình bày. — hạn "))
    #expect(shared.contains("\n\nÝ chính\n• Ra mắt dời sang tháng Năm."))
    #expect(!shared.contains("Recorded") && !shared.contains("due"))
  }

  /// A ready Note of two Segments stored out of order.
  func spoken(stages: NoteStages?) -> Note {
    let note = Note(id: UUID(), recordedAt: Date(timeIntervalSince1970: 1_797_235_200))
    note.status = .ready
    note.title = "Deck for Lan"
    note.stages = stages
    note.segments = [
      Segment(id: 1, startMilliseconds: 5_000, durationMilliseconds: 2_000, text: " Gửi thứ Sáu. "),
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 2_000, text: "Send Lan the deck."),
    ]
    return note
  }

  func text(_ note: Note, _ content: ShareContent, _ locale: Locale = ShareTextTests.english)
    -> String
  {
    ShareText.format(note, content, locale: locale, timeZone: Self.utc)
      .replacingOccurrences(of: "\u{202F}", with: " ")
  }

  @Test func aTranscriptIsSharedInTheOrderItWasSaidUnderItsTitle() {
    let note = spoken(stages: NoteStages(transcription: .apple, writing: nil))

    #expect(
      text(note, .transcript) == """
        Deck for Lan
        Recorded Mon, Dec 14, 2026 at 8:00 AM

        Send Lan the deck.

        Gửi thứ Sáu.
        """)
    #expect(ShareContent.standard(for: note) == .transcript)
  }

  @Test func aNoteIsSharedWithItsTranscriptAfterIt() {
    let note = spoken(stages: NoteStages(transcription: .apple, writing: .apple))

    #expect(
      text(note, .noteAndTranscript)
        == text(note, .note) + "\n\nTranscript\n\nSend Lan the deck.\n\nGửi thứ Sáu.")
    #expect(
      text(note, .noteAndTranscript, Locale(identifier: "vi")).contains("\n\nBản chép lời\n\nSend"))
    #expect(!text(note, .note).contains("Gửi thứ Sáu."))
    #expect(ShareContent.standard(for: note) == .note)
  }
}
