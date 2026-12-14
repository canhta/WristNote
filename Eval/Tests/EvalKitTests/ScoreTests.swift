import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

@Suite struct ScoreTests {
  private let gold = GoldNote(
    recordedAt: Date(timeIntervalSince1970: 0),
    timeZone: "Asia/Ho_Chi_Minh",
    mode: .memo,
    vocabulary: [],
    items: [
      GoldItem(kind: .commitment, text: "Send Lan the deck.", mustMention: ["lan", "deck"]),
      GoldItem(
        kind: .commitment, text: "Email Tuấn the proposal.",
        mustMention: ["tuấn", "proposal|đề xuất"]),
      GoldItem(kind: .ask, text: "Review Minh's budget.", mustMention: ["budget"]),
    ]
  )

  private func item(_ kind: ItemKind, _ text: String) -> ItemContent {
    ItemContent(
      kind: kind, text: text, wristText: text, owner: .me, due: nil, confidence: 0.9,
      evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
  }

  private func draft(_ items: [ItemContent]) -> NoteDraft {
    NoteDraft(title: "t", oneLiner: "o", mode: .memo, items: items, segments: [])
  }

  @Test func aCommitmentIsRecalledWhenAPredictedCommitmentMentionsEveryRequiredTerm() {
    let score = Score(
      draft: draft([
        item(.commitment, "Send the revised Deck to Lan by Friday."),
        item(.commitment, "Gửi email cho anh Tuan về đề xuất."),
      ]),
      gold: gold
    )
    #expect(score.goldCommitments == 2)
    #expect(score.recalledCommitments == 2)
  }

  @Test func aCommitmentPredictedUnderAnotherKindIsNotRecalled() {
    let score = Score(draft: draft([item(.task, "Send Lan the deck.")]), gold: gold)
    #expect(score.recalledCommitments == 0)
    #expect(score.hallucinatedItems == 0)
  }

  @Test func aPredictedItemMatchingNoGoldItemIsHallucinated() {
    let score = Score(
      draft: draft([
        item(.ask, "Minh wants the budget reviewed."),
        item(.commitment, "Call the bank about the loan."),
      ]),
      gold: gold
    )
    #expect(score.predictedItems == 2)
    #expect(score.hallucinatedItems == 1)
  }

  @Test func totalsPoolEveryFixture() {
    let first = Score(
      goldCommitments: 2, recalledCommitments: 2, predictedItems: 4, hallucinatedItems: 0)
    let second = Score(
      goldCommitments: 3, recalledCommitments: 2, predictedItems: 6, hallucinatedItems: 1)
    let total = Score.total([first, second])
    #expect(total.commitmentRecall == 0.8)
    #expect(total.hallucinationRate == 0.1)
  }
}
