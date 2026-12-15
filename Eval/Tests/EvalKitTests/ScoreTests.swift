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
    language: .english,
    vocabulary: [],
    reviewed: true,
    items: [
      GoldItem(kind: .commitment, text: "Send Lan the deck.", mustMention: ["lan", "deck"]),
      GoldItem(
        kind: .commitment, text: "Email Tuấn the proposal.",
        mustMention: ["tuấn", "proposal|đề xuất"]),
      GoldItem(kind: .ask, text: "Review Minh's budget.", mustMention: ["budget"]),
    ]
  )

  private func item(_ kind: ItemKind, _ text: String, owner: Owner = .me) -> DraftItem {
    DraftItem(
      kind: kind, text: text, wristText: text, owner: owner, due: nil, confidence: 0.9,
      evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
  }

  private func draft(_ items: [DraftItem]) -> NoteDraft {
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
      goldCommitments: 2, recalledCommitments: 2, predictedItems: 4, hallucinatedItems: 0,
      misattributedItems: 1)
    let second = Score(
      goldCommitments: 3, recalledCommitments: 2, predictedItems: 6, hallucinatedItems: 1,
      misattributedItems: 1)
    let total = Score.total([first, second])
    #expect(total.commitmentRecall == 0.8)
    #expect(total.hallucinationRate == 0.1)
    #expect(total.misattributionRate == 0.2)
  }

  @Test func aCommitmentThatMatchesAGoldFollowUpIsMisattributedNotHallucinated() {
    let gold = GoldNote(
      recordedAt: Date(timeIntervalSince1970: 0), timeZone: "Asia/Ho_Chi_Minh", mode: .meeting,
      language: .english,
      vocabulary: [],
      reviewed: true,
      items: [
        GoldItem(
          kind: .followUp, text: "Huy will send the pricing breakdown.", mustMention: ["breakdown"])
      ])
    let score = Score(
      draft: draft([item(.commitment, "I need to send a breakdown of the new pricing.")]),
      gold: gold)
    #expect(score.misattributedItems == 1)
    #expect(score.hallucinatedItems == 0)
    #expect(score.misattributionRate == 1)
  }

  @Test func aCommitmentOwnedBySomeoneElseIsMisattributedAndNotRecalled() {
    for owner in [Owner.others, .named("Huy")] {
      let score = Score(
        draft: draft([item(.commitment, "Send Lan the deck.", owner: owner)]), gold: gold)
      #expect(score.recalledCommitments == 0)
      #expect(score.misattributedItems == 1)
      #expect(score.hallucinatedItems == 0)
    }
  }

  @Test func aCommitmentWithAnUnknownOwnerIsNotMisattributed() {
    let score = Score(
      draft: draft([item(.commitment, "Send Lan the deck.", owner: .unknown)]), gold: gold)
    #expect(score.recalledCommitments == 1)
    #expect(score.misattributedItems == 0)
  }

  @Test func aFollowUpOwnedByTheWearerIsMisattributed() {
    let gold = GoldNote(
      recordedAt: Date(timeIntervalSince1970: 0), timeZone: "Asia/Ho_Chi_Minh", mode: .meeting,
      language: .english,
      vocabulary: [],
      reviewed: true,
      items: [GoldItem(kind: .followUp, text: "Huy sends the quote.", mustMention: ["quote"])])
    let wrong = Score(draft: draft([item(.followUp, "Waiting on the quote.")]), gold: gold)
    let right = Score(
      draft: draft([item(.followUp, "Waiting on the quote.", owner: .named("Huy"))]), gold: gold)
    #expect(wrong.misattributedItems == 1)
    #expect(right.misattributedItems == 0)
  }

  @Test func anAskIsRightWhateverItsOwnerAndWrongUnderAnotherKind() {
    let asked = Score(
      draft: draft([item(.ask, "Review the budget.", owner: .named("Minh"))]), gold: gold)
    let promised = Score(draft: draft([item(.commitment, "Review the budget.")]), gold: gold)
    #expect(asked.misattributedItems == 0)
    #expect(promised.misattributedItems == 1)
  }

  @Test func oneAgreeingGoldItemIsEnoughWhenAPredictedItemMatchesSeveral() {
    let gold = GoldNote(
      recordedAt: Date(timeIntervalSince1970: 0), timeZone: "Asia/Ho_Chi_Minh", mode: .meeting,
      language: .english,
      vocabulary: [],
      reviewed: true,
      items: [
        GoldItem(kind: .ask, text: "Thao asked for the report.", mustMention: ["report"]),
        GoldItem(kind: .commitment, text: "Send Thao the report.", mustMention: ["report"]),
      ])
    let score = Score(draft: draft([item(.commitment, "Send the report to Thao.")]), gold: gold)
    #expect(score.misattributedItems == 0)
    #expect(score.recalledCommitments == 1)
  }

  @Test func kindsNobodyActsOnAreNotJudgedForAttribution() {
    let score = Score(
      draft: draft([item(.task, "Send Lan the deck."), item(.keyPoint, "Minh's budget.")]),
      gold: gold)
    #expect(score.misattributedItems == 0)
    #expect(score.hallucinatedItems == 0)
  }
}
