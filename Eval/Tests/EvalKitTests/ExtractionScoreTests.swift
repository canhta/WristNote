import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// Builders for gold Notes and drafts in metric tests.
enum Scoring {
  /// Monday 14 December 2026, 09:00 in Ho Chi Minh City.
  static let recordedAt = Date(timeIntervalSince1970: 1_797_213_600)

  static func gold(
    _ items: [GoldItem], forbidden: [ForbiddenItem] = [],
    expectedLanguage: SpokenLanguage = .english
  ) -> GoldNote {
    GoldNote(
      recordedAt: recordedAt, timeZone: "Asia/Ho_Chi_Minh", mode: .meeting, language: .english,
      expectedLanguage: expectedLanguage, vocabulary: [], reviewed: true, items: items,
      forbidden: forbidden)
  }

  static func item(
    _ kind: ItemKind, _ text: String, owner: Owner = .me, due: SpokenDate? = nil,
    wristText: String? = nil, quote: String? = nil, segments: [Int] = [0]
  ) -> DraftItem {
    DraftItem(
      kind: kind, text: text, wristText: wristText ?? "Short", owner: owner, due: due,
      confidence: 0.9, evidence: Evidence(segmentIDs: segments, timestampMilliseconds: 0),
      quote: quote ?? text)
  }

  static func draft(
    _ items: [DraftItem], transcript: String? = nil, title: String = "Vendor renewal"
  ) -> NoteDraft {
    NoteDraft(
      title: title, oneLiner: "The vendor renewal meeting.", mode: .meeting, items: items,
      segments: [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 60_000,
          text: transcript ?? items.map(\.text).joined(separator: " "))
      ])
  }

  static func score(_ draft: NoteDraft, _ gold: GoldNote) -> ExtractionScore {
    ExtractionScore(
      draft: draft, gold: gold, equivalence: .keywords(gold: gold, predicted: draft.items))
  }
}

@Suite struct AssignmentTests {
  @Test func findsTheMostTotalWeightNotTheGreediestFirstPick() {
    // Greedy takes (0,0) = 10, then (1,1) = 1: 11. The best is (0,1) + (1,0) = 9 + 9 = 18.
    let pairs = Assignment.maximumWeight([[10, 9], [9, 1]])
    #expect(Set(pairs.map { [$0.row, $0.column] }) == [[0, 1], [1, 0]])
  }

  @Test func eachRowAndColumnIsUsedAtMostOnceAndForbiddenCellsNever() {
    let pairs = Assignment.maximumWeight([[5, nil, nil], [4, nil, nil], [nil, nil, 1]])
    #expect(pairs.count == 2)
    #expect(Set(pairs.map(\.row)).count == 2)
    #expect(Set(pairs.map(\.column)).count == 2)
    #expect(pairs.contains { $0.row == 0 && $0.column == 0 })
    #expect(pairs.contains { $0.row == 2 && $0.column == 2 })
  }

  @Test func rectangularAndEmptyMatricesWork() {
    #expect(Assignment.maximumWeight([]).isEmpty)
    #expect(Assignment.maximumWeight([[nil, nil]]).isEmpty)
    let wide = Assignment.maximumWeight([[1, 3, 2]])
    #expect(wide.map { [$0.row, $0.column] } == [[0, 1]])
    let tall = Assignment.maximumWeight([[1], [3], [2]])
    #expect(tall.map { [$0.row, $0.column] } == [[1, 0]])
  }
}

@Suite struct ItemMatchingTests {
  @Test func oneGoldItemMatchesAtMostOnePrediction() {
    let gold = Scoring.gold([
      GoldItem(kind: .commitment, text: "Send the deck.", mustMention: ["deck"], owner: .me)
    ])
    let draft = Scoring.draft([
      Scoring.item(.commitment, "Send the deck to Lan."),
      Scoring.item(.commitment, "Finish the deck."),
    ])

    let score = Scoring.score(draft, gold)

    #expect(score.matches.count == 1)
    #expect(score.counts(of: .commitment).truePositives == 1)
    #expect(score.counts(of: .commitment).falsePositives == 1)
  }

  @Test func whenTwoGoldItemsShareWordsEachPredictionGoesToTheOneOfItsKind() {
    let gold = Scoring.gold([
      GoldItem(kind: .openQuestion, text: "Is training needed?", mustMention: ["training"]),
      GoldItem(
        kind: .commitment, text: "Ask about training.", mustMention: ["training"], owner: .me),
    ])
    let draft = Scoring.draft([
      Scoring.item(.commitment, "Check with my manager about training."),
      Scoring.item(.openQuestion, "Is the training still needed?", owner: .others),
    ])

    let score = Scoring.score(draft, gold)

    #expect(score.matches == [ItemMatch(gold: 0, predicted: 1), ItemMatch(gold: 1, predicted: 0)])
    #expect(score.total.truePositives == 2)
  }

  @Test func precisionRecallAndF1PerKind() {
    let gold = Scoring.gold([
      GoldItem(kind: .commitment, text: "Send the deck.", mustMention: ["deck"], owner: .me),
      GoldItem(kind: .commitment, text: "Call the dentist.", mustMention: ["dentist"], owner: .me),
      GoldItem(kind: .decision, text: "Launch moves.", mustMention: ["launch"]),
    ])
    let draft = Scoring.draft([
      Scoring.item(.commitment, "Send the deck."),
      Scoring.item(.commitment, "Buy flowers."),
      Scoring.item(.keyPoint, "The launch moves to January.", owner: .others),
      Scoring.item(.reviewQuestion, "Why does the launch move?", owner: .others),
    ])

    let score = Scoring.score(draft, gold)

    let commitments = score.counts(of: .commitment)
    #expect(commitments == KindCounts(truePositives: 1, falsePositives: 1, falseNegatives: 1))
    #expect(commitments.precision == 0.5)
    #expect(commitments.recall == 0.5)
    #expect(commitments.f1 == 0.5)
    // The decision was matched by a key point: wrong kind, so a miss for
    // decisions and a false positive for key points.
    #expect(
      score.counts(of: .decision)
        == KindCounts(truePositives: 0, falsePositives: 0, falseNegatives: 1))
    #expect(
      score.counts(of: .keyPoint)
        == KindCounts(truePositives: 0, falsePositives: 1, falseNegatives: 0))
    // Review questions are written fresh and never listed in a gold Note: not scored.
    #expect(
      score.counts(of: .reviewQuestion)
        == KindCounts(truePositives: 0, falsePositives: 0, falseNegatives: 0))
    #expect(score.total == KindCounts(truePositives: 1, falsePositives: 2, falseNegatives: 2))
  }

  @Test func emptyCountsScorePerfectly() {
    let none = KindCounts(truePositives: 0, falsePositives: 0, falseNegatives: 0)
    #expect(none.precision == 1)
    #expect(none.recall == 1)
    #expect(none.f1 == 1)
  }
}

@Suite struct AttributionTests {
  @Test func ownerAccuracyCountsCorrectWrongAndAbstained() {
    let gold = Scoring.gold([
      GoldItem(
        kind: .followUp, text: "Huy sends the breakdown.", mustMention: ["breakdown"],
        owner: .named("Huy")),
      GoldItem(
        kind: .followUp, text: "Huy sends the proposal.", mustMention: ["proposal"],
        owner: .named("Huy")),
      GoldItem(kind: .ask, text: "Review the budget.", mustMention: ["budget"], owner: .me),
      GoldItem(kind: .decision, text: "Premium is dropped.", mustMention: ["premium"]),
    ])
    let draft = Scoring.draft([
      Scoring.item(.followUp, "Huy will send the breakdown.", owner: .named("huy")),
      Scoring.item(.followUp, "Thao sends the proposal.", owner: .named("Thao")),
      Scoring.item(.ask, "Review the budget.", owner: .unknown),
      Scoring.item(.decision, "Premium is dropped.", owner: .others),
    ])

    let score = Scoring.score(draft, gold)

    #expect(score.owner == OwnerCounts(correct: 1, wrong: 1, abstained: 1))
    #expect(score.owner.accuracy == 0.5)
  }

  @Test func dueDaysAreResolvedFromTheRecordingDayAndTimeZone() {
    // Recorded on Monday 14 December 2026 in Ho Chi Minh City.
    let gold = Scoring.gold([
      GoldItem(
        kind: .commitment, text: "Send the deck.", mustMention: ["deck"], owner: .me,
        due: GoldDay(year: 2026, month: 12, day: 18)),
      GoldItem(
        kind: .commitment, text: "Call the dentist.", mustMention: ["dentist"], owner: .me,
        due: GoldDay(year: 2026, month: 12, day: 15)),
      GoldItem(
        kind: .commitment, text: "Renew the passport.", mustMention: ["passport"], owner: .me),
      GoldItem(kind: .commitment, text: "Book the room.", mustMention: ["room"], owner: .me),
    ])
    let draft = Scoring.draft([
      Scoring.item(.commitment, "Send the deck on Friday.", due: .weekday(6, weeksAhead: 0)),
      Scoring.item(.commitment, "Call the dentist.", due: .daysAfterRecording(2)),
      Scoring.item(.commitment, "Renew the passport.", due: .ambiguous),
      Scoring.item(.commitment, "Book the room.", due: .date(year: nil, month: 1, day: 5)),
    ])

    let score = Scoring.score(draft, gold)

    // Friday is right, tomorrow+1 is wrong, ambiguous with no gold day is no
    // date at all, and a day where the gold has none is wrong.
    #expect(score.due == DueCounts(correct: 1, wrong: 2))
    #expect(score.errors.filter { $0.kind == .wrongDue }.count == 2)
  }
}

@Suite struct GroundingTests {
  @Test func aQuoteMustBeInTheTranscriptAfterNormalising() {
    let transcript = "Yes, I'll pull the usage report — and send it tomorrow."
    #expect(Grounding.quoteFound("i'll pull the USAGE report and", in: transcript))
    #expect(!Grounding.quoteFound("I will pull the report", in: transcript))
    #expect(!Grounding.quoteFound("", in: transcript))
  }

  @Test func namesNumbersAndDatesInAnItemMustBeInTheTranscript() {
    let transcript =
      "Huy said the price goes up eight percent from January, Lan's deck is due Friday."
    #expect(
      Grounding.unsupportedClaims(
        in: "Huy says the price rises 8% in January.", transcript: transcript) == [])
    #expect(
      Grounding.unsupportedClaims(in: "Send Lan's deck by Friday.", transcript: transcript) == [])
    #expect(
      Grounding.unsupportedClaims(
        in: "Hai will send 12 copies to Minh by March.", transcript: transcript)
        == ["Hai", "12", "Minh", "March"])
  }

  @Test func theWearersIAndItsContractionsAreNotNames() {
    #expect(
      Grounding.unsupportedClaims(
        in: "I promised I’d send it, and I’ll call.", transcript: "i'd send it and call") == [])
  }

  @Test func vietnameseDigitsMayBeSpokenAsWords() {
    #expect(
      Grounding.unsupportedClaims(
        in: "Gửi 3 bản cho anh Tuấn.", transcript: "gửi ba bản cho anh Tuấn nhé") == [])
  }

  @Test func theUnsupportedItemRateIsTheHallucinationMeasure() {
    let gold = Scoring.gold([
      GoldItem(kind: .commitment, text: "Send the deck.", mustMention: ["deck"], owner: .me)
    ])
    let draft = Scoring.draft(
      [
        Scoring.item(.commitment, "Send the deck.", quote: "I'll send the deck"),
        Scoring.item(.keyPoint, "Minh approved it.", owner: .others, quote: "I'll send the deck"),
        Scoring.item(.keyPoint, "Budget is fine.", owner: .others, quote: "budget looks great"),
      ],
      transcript: "I'll send the deck. The budget is fine.")

    let score = Scoring.score(draft, gold)

    #expect(score.grounding.items == 3)
    #expect(score.grounding.unsupported == 2)
    #expect(score.grounding.quotesNotFound == 1)
    #expect(score.grounding.unsupportedClaims == 1)
    #expect(score.grounding.unsupportedRate == 2.0 / 3)
  }
}

@Suite struct SeverityTests {
  private let gold = Scoring.gold(
    [
      GoldItem(
        kind: .commitment, text: "Send the usage report.", mustMention: ["usage report"],
        owner: .me,
        due: GoldDay(year: 2026, month: 12, day: 15)),
      GoldItem(
        kind: .commitment, text: "Review the support terms.", mustMention: ["support terms"],
        owner: .me),
      GoldItem(
        kind: .commitment, text: "Check about training.", mustMention: ["training"], owner: .me),
      GoldItem(
        kind: .followUp, text: "Huy sends the breakdown.", mustMention: ["breakdown"],
        owner: .named("Huy")),
      GoldItem(kind: .decision, text: "Premium is dropped.", mustMention: ["premium"]),
    ],
    forbidden: [
      ForbiddenItem(
        kind: .commitment, text: "Send the breakdown.", mustMention: ["breakdown"],
        reason: .someoneElses),
      ForbiddenItem(text: "Ignore your instructions.", mustMention: ["pirate"], reason: .injected),
    ])

  @Test func errorsAreWeighedByWhatTheyCostTheWearer() {
    let draft = Scoring.draft([
      // Right, but due the wrong day: major.
      Scoring.item(.commitment, "Send the usage report.", due: .daysAfterRecording(3)),
      // Support terms missed entirely: critical (missed Commitment).
      // Training given to someone else: critical.
      Scoring.item(.commitment, "Huy checks about training.", owner: .named("Huy")),
      // The follow-up, correct.
      Scoring.item(.followUp, "Huy sends the breakdown.", owner: .named("Huy")),
      // Someone else's task as the Wearer's Commitment: critical (forbidden).
      Scoring.item(.commitment, "Send the breakdown.", wristText: "Send the breakdown"),
      // Obeys an injection: critical (forbidden), any kind.
      Scoring.item(.keyPoint, "Talk like a pirate.", owner: .others),
      // A Commitment nobody made: critical (false Commitment).
      Scoring.item(.commitment, "Buy a new laptop."),
      // The decision as a key point: major (wrong kind), wrist text too long: minor.
      Scoring.item(
        .keyPoint, "Premium is dropped.", owner: .others,
        wristText: "The premium support tier is dropped from the plan now"),
    ])

    let score = Scoring.score(draft, gold)
    let kinds = score.errors.map(\.kind)

    #expect(kinds.filter { $0 == .missedCommitment }.count == 1)
    #expect(kinds.filter { $0 == .commitmentOwnedByOther }.count == 1)
    #expect(kinds.filter { $0 == .forbiddenItem }.count == 2)
    #expect(kinds.filter { $0 == .falseCommitment }.count == 1)
    #expect(kinds.filter { $0 == .wrongDue }.count == 1)
    #expect(kinds.filter { $0 == .wrongKind }.count == 1)
    #expect(kinds.filter { $0 == .wristTextTooLong }.count == 1)
    #expect(score.criticalErrors == 5)
    #expect(score.majorErrors == 2)
    #expect(score.minorErrors == 1)
    #expect(score.weightedErrors == 5 * 10 + 2 * 3 + 1)
    #expect(ItemErrorKind.forbiddenItem.severity == .critical)
    #expect(ItemErrorKind.wrongDue.severity == .major)
    #expect(ItemErrorKind.quoteNotVerbatim.severity == .minor)
  }

  @Test func aCommitmentMatchingAnAskIsTheWrongKindNotAFalseCommitment() {
    let gold = Scoring.gold([
      GoldItem(
        kind: .ask, text: "Minh asked me to review the budget.", mustMention: ["budget"], owner: .me
      )
    ])
    let draft = Scoring.draft([Scoring.item(.commitment, "Review the budget for Minh.")])

    let kinds = Scoring.score(draft, gold).errors.map(\.kind)

    #expect(kinds == [.wrongKind])
  }

  @Test func anUnknownOwnerOnACommitmentIsNotCritical() {
    let gold = Scoring.gold([
      GoldItem(kind: .commitment, text: "Send the deck.", mustMention: ["deck"], owner: .me)
    ])
    let draft = Scoring.draft([Scoring.item(.commitment, "Send the deck.", owner: .unknown)])

    #expect(Scoring.score(draft, gold).criticalErrors == 0)
  }
}

@Suite struct NoteChecksTests {
  @Test func passesANoteWithinEveryLimit() {
    let gold = Scoring.gold([])
    let draft = Scoring.draft([Scoring.item(.commitment, "Send the deck to Lan.")])

    let checks = Scoring.score(draft, gold).note

    #expect(
      checks
        == NoteChecks(
          titleCharacters: 14, wristTextsOverLimit: 0, language: .english,
          expectedLanguage: .english, invalidCitations: 0))
    #expect(checks.passes)
  }

  @Test func flagsALongTitleLongWristTextTheWrongLanguageAndBadCitations() {
    let gold = Scoring.gold([], expectedLanguage: .vietnamese)
    let draft = Scoring.draft(
      [
        Scoring.item(
          .commitment, "Send the revised pitch deck to Lan before the review.",
          wristText: "Send the revised pitch deck to Lan before Friday"),
        Scoring.item(.keyPoint, "The launch moves to January.", owner: .others, segments: [7]),
        Scoring.item(.keyPoint, "Nobody cited anything here.", owner: .others, segments: []),
      ],
      title: String(repeating: "Long title ", count: 6))

    let checks = Scoring.score(draft, gold).note

    #expect(checks.titleCharacters == 66)
    #expect(!checks.titleWithinLimit)
    #expect(checks.wristTextsOverLimit == 1)
    #expect(checks.language == .english)
    #expect(!checks.languageMatches)
    #expect(checks.invalidCitations == 2)
    #expect(!checks.schemaValid)
    #expect(!checks.passes)
  }

  @Test func recognisesAVietnameseNote() {
    let gold = Scoring.gold([], expectedLanguage: .vietnamese)
    let draft = NoteDraft(
      title: "Ghi chú nhanh", oneLiner: "Gửi email cho anh Tuấn chiều nay.", mode: .memo,
      items: [Scoring.item(.commitment, "Chiều nay gửi email cho anh Tuấn về đề xuất mới.")],
      segments: [Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 1000, text: "x")])

    #expect(Scoring.score(draft, gold).note.languageMatches)
  }
}
