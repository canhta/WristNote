import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

/// Who is speaking, as the extraction model reads it, and what of it must
/// never reach a Note (ADR-0014).
@Suite struct SpeakerTurnTests {
  private static func turn(_ start: Int, _ end: Int, _ speaker: Int) -> SpeakerTurn {
    SpeakerTurn(startMilliseconds: start, endMilliseconds: end, speaker: speaker)
  }

  private static func message(_ text: String, turns: [SpeakerTurn]) -> String {
    let audio = SegmentAudio(
      id: 0, audio: URL(filePath: "/0.m4a"), startMilliseconds: 0, durationMilliseconds: 10_000,
      turns: turns)
    let segment = Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 10_000, text: text)
    return NoteSchema.userMessage(
      segments: [segment], input: EngineFixture.input(segments: [audio]))
  }

  @Test func theModelReadsWhoSaysEachSentence() {
    let message = Self.message(
      "Can you send the icons? Yes, I'll send them tomorrow. Thanks.",
      turns: [Self.turn(0, 2_300, 4), Self.turn(2_500, 5_400, 1), Self.turn(5_600, 6_200, 4)])
    #expect(
      message.contains(
        """
        [0] Speaker A: Can you send the icons?
        Speaker B: Yes, I'll send them tomorrow.
        Speaker A: Thanks.
        """))
  }

  @Test func noWordIsLostWhenTheTurnsAndTheWordsDisagree() {
    let text = "được mình sẽ gửi tài liệu cho Lan, trước thứ Năm nhé"
    let parts = SpokenParts.parts(
      of: text, turns: [Self.turn(0, 400, 0), Self.turn(300, 9_000, 1), Self.turn(9_000, 9_010, 2)])
    #expect(parts.map(\.text).joined(separator: " ") == text)
  }

  @Test func aRecordingWithoutTurnsReadsAsPlainText() {
    #expect(Self.message("Buy milk.", turns: []).contains("[0] Buy milk."))
  }

  @Test(arguments: [("en", "Someone", "someone"), ("vi", "Một người", "một người")])
  func aLabelTheModelWroteNeverReachesTheNote(
    language: String, atStart: String, inside: String
  ) throws {
    let reply = """
      {"chosenLanguage": "\(language)", "title": "Speaker B", "oneLiner": "O.", "mode": "meeting",
       "items": [{"kind": "followUp", "text": "Waiting for Speaker C’s icons.",
         "toDoTitle": "", "toDoDetails": "", "urgent": false, "wristText": "Speaker C sends icons",
         "owner": {"kind": "named", "name": "Speaker C"}, "due": null, "confidence": 0.9,
         "segmentIDs": [0], "quote": "I can send"}],
       "flags": [{"mark": 1, "summary": "Asked Speaker B."}]}
      """
    let draft = try JSONDecoder().decode(NoteSchema.Note.self, from: Data(reply.utf8))
      .draft(segments: [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 1_000, text: "I can send the icons.")
      ])
    #expect(draft.title == atStart)
    #expect(draft.items.map(\.text) == ["Waiting for \(inside)’s icons."])
    #expect(draft.items.map(\.wristText) == ["\(atStart) sends icons"])
    #expect(draft.items.map(\.owner) == [.others])
    #expect(draft.flags.map(\.summary) == ["Asked \(inside)."])
  }

  @Test(arguments: [
    ("me", Owner.me), ("The Wearer", .me), ("someone", .others), ("named", .unknown),
    ("Huy", .named("Huy")),
  ])
  func aNameThatIsAWordOfTheSchemaIsNoPerson(name: String, owner: Owner) {
    #expect(NoteSchema.owner(.init(kind: "named", name: name)) == owner)
  }

  @Test func wordsReallySaidAreKept() {
    let said = Segment(
      id: 0, startMilliseconds: 0, durationMilliseconds: 1_000, text: "Move speaker B to the hall.")
    let labels = SpeakerLabels(segments: [said], vietnamese: false)
    #expect(labels.removed(from: "Move Speaker B to the hall.") == "Move Speaker B to the hall.")
  }
}
