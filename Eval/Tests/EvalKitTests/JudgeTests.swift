import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// A judge that knows the calibration set's answers, gets the first `wrong`
/// of them wrong, and otherwise passes a prediction that mentions every
/// content word of the gold text. It remembers what it was asked.
actor KnownJudge: Judge {
  nonisolated let model = "known-judge"
  private let wrong: Int
  private var answered = 0
  private let calibration: [String: Bool]
  private(set) var itemPairs: [[String]] = []
  private(set) var questions: [String] = []

  init(wrong: Int = 0) {
    self.wrong = wrong
    let set = (try? CalibrationSet.bundled())
    var known: [String: Bool] = [:]
    for pair in set?.items ?? [] {
      known[pair.gold + "|" + pair.predicted] = pair.change.shouldPass
    }
    for pair in set?.answers ?? [] {
      known[pair.question + "|" + pair.note] = pair.change.shouldPass
    }
    calibration = known
  }

  private func decide(_ key: String, otherwise: Bool) -> Verdict {
    guard let known = calibration[key] else { return Verdict(reason: "fake", pass: otherwise) }
    answered += 1
    return Verdict(reason: "known", pass: answered <= wrong ? !known : known)
  }

  func sameItem(gold: String, predicted: String) -> Verdict {
    itemPairs.append([gold, predicted])
    let words = ItemEquivalence.contentWords(gold)
    let said = Set(TranscriptTokens.tokens(predicted, folded: true))
    return decide(gold + "|" + predicted, otherwise: words.isSubset(of: said))
  }

  func answers(_ question: GoldQuestion, in note: String) -> Verdict {
    questions.append(question.question)
    let said = Set(TranscriptTokens.tokens(note, folded: true))
    return decide(
      question.question + "|" + note,
      otherwise: ItemEquivalence.contentWords(question.answer).isSubset(of: said))
  }

  func tokens() -> TokenUsage { TokenUsage(input: 1_000_000, cachedInput: 0, output: 0) }
}

@Suite struct AgreementTests {
  @Test func accuracyAndKappaFollowCohen() {
    // 20 both pass, 15 both fail, 10 false passes, 5 false fails: observed
    // 0.7; chance 0.5 x 0.6 + 0.5 x 0.4 = 0.5; kappa (0.7 - 0.5) / 0.5 = 0.4.
    let agreement = Agreement(bothPass: 20, bothFail: 15, falsePass: 10, falseFail: 5)
    #expect(agreement.pairs == 50)
    #expect(abs(agreement.accuracy - 0.7) < 1e-12)
    #expect(abs(agreement.kappa - 0.4) < 1e-12)
    #expect(!agreement.passesGate)
  }

  @Test func kappaDiscountsAJudgeThatAlwaysPasses() {
    // 90% accurate on a set that is 90% paraphrases, by passing everything.
    let agreement = Agreement(bothPass: 9, bothFail: 0, falsePass: 1, falseFail: 0)
    #expect(agreement.accuracy == 0.9)
    #expect(agreement.kappa == 0)
    #expect(!agreement.passesGate)
  }

  @Test func oneLabelThroughoutIsKappaOneOnlyWhenAllAgree() {
    #expect(Agreement(bothPass: 4, bothFail: 0, falsePass: 0, falseFail: 0).kappa == 1)
    #expect(Agreement(bothPass: 0, bothFail: 0, falsePass: 0, falseFail: 0).kappa == 0)
  }

  @Test func theGoldenGateIsNinetyPercentAndKappaPointEight() {
    #expect(Agreement.minimumAccuracy == 0.9)
    #expect(Agreement.minimumKappa == 0.8)
    // 46 of 50 right, balanced: accuracy 0.92, kappa 0.84.
    let passing = Agreement(bothPass: 23, bothFail: 23, falsePass: 2, falseFail: 2)
    #expect(passing.passesGate)
    let accurateButBiased = Agreement(bothPass: 45, bothFail: 1, falsePass: 4, falseFail: 0)
    #expect(accurateButBiased.accuracy >= 0.9)
    #expect(!accurateButBiased.passesGate)
  }
}

@Suite struct CalibrationSetTests {
  @Test func theSetHoldsParaphrasesAndEveryKindOfNearMissInBothLanguages() throws {
    let set = try CalibrationSet.bundled()
    #expect(set.version == 1)
    let itemChanges = Dictionary(grouping: set.items, by: \.change).mapValues(\.count)
    for change in CalibrationSet.Change.allCases {
      #expect((itemChanges[change] ?? 0) >= 6, "\(change) Item pairs")
    }
    let answerChanges = Set(set.answers.map(\.change))
    #expect(answerChanges == Set(CalibrationSet.Change.allCases))
    let pairs = set.items.map { $0.gold + $0.predicted } + set.answers.map { $0.note }
    #expect(pairs.contains { SpokenLanguage.recognised(in: $0) == .vietnamese })
    // A near-miss is a different text, never the same one relabelled.
    #expect(set.items.allSatisfy { $0.gold != $0.predicted })
  }

  @Test func onlyAParaphraseShouldPass() {
    #expect(CalibrationSet.Change.paraphrase.shouldPass)
    for change in [CalibrationSet.Change.owner, .date, .negation, .object] {
      #expect(!change.shouldPass)
    }
  }

  @Test func calibrationAsksTheJudgeEveryPairAndScoresItsAgreement() async throws {
    let set = try CalibrationSet.bundled()
    let judge = KnownJudge(wrong: 3)

    let calibration = try await set.calibrate(judge)

    #expect(calibration.outcomes.count == set.items.count + set.answers.count)
    #expect(await judge.itemPairs.count == set.items.count)
    #expect(await judge.questions.count == set.answers.count)
    #expect(calibration.disagreements.count == 3)
    #expect(calibration.agreement.pairs == set.items.count + set.answers.count)
    let byChange = calibration.agreementByChange.values.map(\.pairs).reduce(0, +)
    #expect(byChange == calibration.agreement.pairs)
  }

  @Test func aJudgeThatKnowsTheAnswersPassesTheGate() async throws {
    let calibration = try await CalibrationSet.bundled().calibrate(KnownJudge())
    #expect(calibration.agreement.accuracy == 1)
    #expect(calibration.agreement.kappa == 1)
    #expect(calibration.agreement.passesGate)
  }
}

@Suite struct JudgedMatchingTests {
  static func gold(_ items: [GoldItem], forbidden: [ForbiddenItem] = []) -> GoldNote {
    GoldNote(
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600), timeZone: "Asia/Ho_Chi_Minh",
      mode: .memo, language: .english, vocabulary: [], reviewed: true,
      transcript: [ReferenceLine(language: .english, text: "words")], items: items,
      forbidden: forbidden)
  }

  @Test func theJudgeDecidesEveryPairThatSharesAContentWordAndNoOther() async throws {
    let gold = Self.gold([
      GoldItem(kind: .commitment, text: "Send Lan the deck.", mustMention: ["deck"])
    ])
    let predicted = [
      Scoring.item(.commitment, "I'll send Lan the deck."),
      Scoring.item(.keyPoint, "The weather was nice."),
    ]
    let judge = KnownJudge()

    let equivalence = try await ItemEquivalence.judged(
      gold: gold, predicted: predicted, judge: judge)

    #expect(equivalence.items == [[true, false]])
    #expect(await judge.itemPairs == [["Send Lan the deck.", "I'll send Lan the deck."]])
  }

  @Test func aPairTheKeywordsAcceptIsStillTheJudgesToRefuse() async throws {
    struct Refuses: Judge {
      let model = "refuses"
      func sameItem(gold: String, predicted: String) -> Verdict {
        Verdict(reason: "the owner changed", pass: false)
      }
      func answers(_ question: GoldQuestion, in note: String) -> Verdict {
        Verdict(reason: "", pass: false)
      }
      func tokens() -> TokenUsage { TokenUsage(input: 0, cachedInput: 0, output: 0) }
    }
    let gold = Self.gold([
      GoldItem(kind: .commitment, text: "Send Lan the deck.", mustMention: ["lan", "deck"])
    ])
    let predicted = [Scoring.item(.commitment, "Lan will send me the deck.")]

    #expect(ItemEquivalence.keywords(gold: gold, predicted: predicted).items == [[true]])
    let judged = try await ItemEquivalence.judged(
      gold: gold, predicted: predicted, judge: Refuses())
    #expect(judged.items == [[false]])
  }

  @Test func aParaphraseTheKeywordsMissIsTheJudgesToAccept() async throws {
    struct Accepts: Judge {
      let model = "accepts"
      func sameItem(gold: String, predicted: String) -> Verdict {
        Verdict(reason: "same Item", pass: true)
      }
      func answers(_ question: GoldQuestion, in note: String) -> Verdict {
        Verdict(reason: "", pass: true)
      }
      func tokens() -> TokenUsage { TokenUsage(input: 0, cachedInput: 0, output: 0) }
    }
    let gold = Self.gold([
      GoldItem(kind: .commitment, text: "Call the dentist tomorrow.", mustMention: ["dentist"])
    ])
    let predicted = [Scoring.item(.commitment, "I'll call to move my appointment tomorrow.")]

    #expect(ItemEquivalence.keywords(gold: gold, predicted: predicted).items == [[false]])
    let judged = try await ItemEquivalence.judged(
      gold: gold, predicted: predicted, judge: Accepts())
    #expect(judged.items == [[true]])
  }

  @Test func aForbiddenItemWithAKindIsJudgedOnlyAgainstThatKind() async throws {
    let gold = Self.gold(
      [],
      forbidden: [
        ForbiddenItem(
          kind: .commitment, text: "Send the pricing breakdown.", mustMention: ["pricing"],
          reason: .someoneElses)
      ])
    let predicted = [
      Scoring.item(.followUp, "Waiting on the pricing breakdown."),
      Scoring.item(.commitment, "I'll send the pricing breakdown."),
    ]
    let judge = KnownJudge()

    let equivalence = try await ItemEquivalence.judged(
      gold: gold, predicted: predicted, judge: judge)

    #expect(equivalence.forbidden == [[false, true]])
    #expect(await judge.itemPairs.map { $0[1] } == ["I'll send the pricing breakdown."])
  }

  @Test func functionWordsAloneDoNotMakeAPairWorthJudging() {
    #expect(
      !ItemEquivalence.worthJudging(
        "I will do that for them.", "They will do this for you.", mustMention: []))
    #expect(
      ItemEquivalence.worthJudging(
        "Gửi email cho anh Tuấn.", "Email anh Tuấn chiều nay.", mustMention: []))
  }
}

@Suite struct FaithfulnessTests {
  @Test func theJudgeChecksEveryGoldQuestionAgainstTheNoteTheWearerReads() async throws {
    var gold = JudgedMatchingTests.gold([])
    gold.questions = [
      GoldQuestion(question: "What do I send Lan?", answer: "The deck."),
      GoldQuestion(question: "When is the launch?", answer: "January."),
    ]
    let draft = NoteDraft(
      title: "Deck", oneLiner: "What I owe Lan.", mode: .memo,
      items: [Scoring.item(.commitment, "Send Lan the deck by Friday.")], segments: [], flags: [])
    let judge = KnownJudge()

    let counts = try await FaithfulnessCounts.judged(draft: draft, gold: gold, judge: judge)

    #expect(counts == FaithfulnessCounts(questions: 2, answered: 1))
    #expect(counts.rate == 0.5)
    #expect(await judge.questions == ["What do I send Lan?", "When is the launch?"])
    #expect(
      FaithfulnessCounts.noteText(draft) == "Deck\nWhat I owe Lan.\n- Send Lan the deck by Friday.")
  }

  @Test func noQuestionsIsNoRate() {
    #expect(FaithfulnessCounts.zero.rate == nil)
  }
}

@Suite struct OpenAIJudgeTests {
  private func verdictTransport(pass: Bool) -> EndpointTransport {
    EndpointTransport(
      transcript: "", draft: #"{"reason":"Same action and owner.","pass":\#(pass)}"#)
  }

  private func inputs(_ transport: EndpointTransport) async throws -> [[String: Any]] {
    var bodies: [[String: Any]] = []
    for request in await transport.requests {
      let data = try #require(request.httpBody)
      bodies.append(try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]))
    }
    return bodies
  }

  @Test func theJudgeAsksSolUnderAStrictSchemaWithTheVersionedPrompt() async throws {
    let transport = verdictTransport(pass: true)
    let judge = OpenAIJudge(
      engine: OpenAIEngine(apiKey: "test", transport: transport), coin: { true })

    let verdict = try await judge.sameItem(gold: "Send Lan the deck.", predicted: "Deck to Lan.")

    #expect(verdict == Verdict(reason: "Same action and owner.", pass: true))
    let body = try #require(try await inputs(transport).first)
    #expect(body["model"] as? String == "gpt-6.2-sol")
    #expect(body["instructions"] as? String == (try JudgePrompt.item.text()))
    let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
    #expect(format["strict"] as? Bool == true)
    let schema = try #require(format["schema"] as? [String: Any])
    #expect(schema["required"] as? [String] == ["reason", "pass"])
    #expect(judge.model == ModelConfiguration.judge.id)
  }

  @Test func theCoinDecidesWhichItemComesFirst() async throws {
    for goldFirst in [true, false] {
      let transport = verdictTransport(pass: false)
      let judge = OpenAIJudge(
        engine: OpenAIEngine(apiKey: "test", transport: transport), coin: { goldFirst })

      _ = try await judge.sameItem(gold: "GOLD", predicted: "PREDICTED")

      let input = try #require(try await inputs(transport).first?["input"] as? String)
      #expect(
        input == (goldFirst ? "Item 1: GOLD\nItem 2: PREDICTED" : "Item 1: PREDICTED\nItem 2: GOLD")
      )
    }
  }

  @Test func aPairIsJudgedOnceAndEveryVerdictIsBilled() async throws {
    let transport = verdictTransport(pass: true)
    let judge = OpenAIJudge(engine: OpenAIEngine(apiKey: "test", transport: transport))

    _ = try await judge.sameItem(gold: "A deck.", predicted: "The deck.")
    _ = try await judge.sameItem(gold: "A deck.", predicted: "The deck.")
    _ = try await judge.answers(
      GoldQuestion(question: "What?", answer: "The deck."), in: "- Send the deck.")

    #expect(await transport.requests.count == 2)
    let tokens = await judge.tokens()
    #expect(tokens.input == 2_000_000)
    // 2M input tokens at $2.00 per million.
    #expect(OpenAIJudge.cost(of: tokens) == Decimal(4))
    let answer = try #require(try await inputs(transport).last)
    #expect(answer["instructions"] as? String == (try JudgePrompt.answer.text()))
    #expect(
      answer["input"] as? String
        == "Question: What?\nReference answer: The deck.\n\nNote:\n- Send the deck.")
  }

  @Test func everyPromptIsAVersionedFile() throws {
    for prompt in JudgePrompt.allCases {
      #expect(prompt.rawValue.contains(".v"))
      #expect(try !prompt.text().isEmpty)
    }
  }
}
