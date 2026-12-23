import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// A judge that knows both calibration splits' answers, gets the first
/// `wrong` of them wrong, and otherwise passes a prediction that mentions
/// every content word of the gold text. It remembers what it was asked.
actor KnownJudge: Judge {
  nonisolated let model: String
  /// Enough wrong answers to fail the gate on the held-out split.
  static let belowTheGate = 40
  private let wrong: Int
  private var answered = 0
  private let calibration: [String: Bool]
  private let adherence: [String: Bool]
  private(set) var itemPairs: [[String]] = []
  private(set) var questions: [String] = []
  private(set) var adherenceChecks: [AdherenceCheck] = []

  /// `adherence` are template-adherence pairs whose answers it knows besides
  /// the bundled tuning split's.
  init(wrong: Int = 0, adherence extra: [AdherencePair] = [], model: String = "known-judge") {
    self.model = model
    self.wrong = wrong
    var pairs: [String: Bool] = [:]
    let bundled = (try? AdherenceSet.bundled(.tuning))?.adherence ?? []
    for pair in bundled + extra { pairs[pair.check.input] = pair.expected }
    adherence = pairs
    var known: [String: Bool] = [:]
    for split in CalibrationSplit.allCases {
      let set = try? CalibrationSet.bundled(split)
      for pair in set?.items ?? [] { known[pair.gold + "|" + pair.predicted] = pair.expected }
      for pair in set?.answers ?? [] { known[pair.question + "|" + pair.note] = pair.expected }
    }
    calibration = known
  }

  private func decide(_ key: String, otherwise: Bool) -> JudgeVerdict {
    guard let known = calibration[key] else { return JudgeVerdict(reason: "fake", pass: otherwise) }
    answered += 1
    return JudgeVerdict(reason: "known", pass: answered <= wrong ? !known : known)
  }

  func sameItem(gold: String, predicted: String) -> JudgeVerdict {
    itemPairs.append([gold, predicted])
    let words = ItemEquivalence.contentWords(gold)
    let said = Set(TranscriptTokens.tokens(predicted, folded: true))
    return decide(gold + "|" + predicted, otherwise: words.isSubset(of: said))
  }

  func answers(_ question: GoldQuestion, in note: String) -> JudgeVerdict {
    questions.append(question.question)
    let said = Set(TranscriptTokens.tokens(note, folded: true))
    return decide(
      question.question + "|" + note,
      otherwise: ItemEquivalence.contentWords(question.answer).isSubset(of: said))
  }

  func adheres(_ check: AdherenceCheck) -> AdherenceVerdict {
    adherenceChecks.append(check)
    if let known = adherence[check.input] {
      answered += 1
      let pass = answered <= wrong ? !known : known
      return AdherenceVerdict(reason: "known", present: pass, pass: pass)
    }
    let present = check.note.contains {
      $0.heading == check.section.heading && !$0.text.isEmpty
    }
    return AdherenceVerdict(reason: "fake", present: present, pass: present)
  }

  func cost() -> Decimal { Decimal(1) / 10 }
}

@Suite struct JudgeGateTests {
  /// Agreement with these counts of judged pairs.
  static func agreement(bothPass: Int, bothFail: Int, falsePass: Int, falseFail: Int) -> Agreement {
    let pairs: [(reference: Bool, rated: Bool)] =
      Array(repeating: (true, true), count: bothPass)
      + Array(repeating: (false, false), count: bothFail)
      + Array(repeating: (false, true), count: falsePass)
      + Array(repeating: (true, false), count: falseFail)
    return Agreement(pairs: pairs)
  }

  @Test func theGoldenGateIsNinetyPercentAndKappaPointEight() {
    #expect(Agreement.minimumAccuracy == 0.9)
    #expect(Agreement.minimumKappa == 0.8)
    // 46 of 50 right, balanced: accuracy 0.92, kappa 0.84.
    let passing = Self.agreement(bothPass: 23, bothFail: 23, falsePass: 2, falseFail: 2)
    #expect(abs(passing.kappa - 0.84) < 1e-12)
    #expect(passing.passesGate)
  }

  @Test func anAccurateJudgeThatPassesTooMuchFailsTheGateOnKappa() {
    let biased = Self.agreement(bothPass: 45, bothFail: 1, falsePass: 4, falseFail: 0)
    #expect(biased.accuracy >= 0.9)
    #expect(biased.kappa < 0.8)
    #expect(!biased.passesGate)
    // Passing everything on a set that is 90% paraphrases: kappa 0.
    let alwaysPasses = Self.agreement(bothPass: 9, bothFail: 0, falsePass: 1, falseFail: 0)
    #expect(alwaysPasses.accuracy == 0.9)
    #expect(alwaysPasses.kappa == 0)
    #expect(!alwaysPasses.passesGate)
  }

  @Test func aJudgeBelowNinetyPercentFailsTheGateWhateverItsKappa() {
    let agreement = Self.agreement(bothPass: 22, bothFail: 22, falsePass: 3, falseFail: 3)
    #expect(agreement.accuracy == 0.88)
    #expect(!agreement.passesGate)
  }
}

@Suite struct CalibrationSetTests {
  @Test func theTuningSplitHoldsParaphrasesAndNearMissesInBothLanguages() throws {
    let set = try CalibrationSet.bundled(.tuning)
    #expect(set.items.count == 42)
    #expect(set.answers.count == 12)
    let changes = Dictionary(grouping: set.items, by: \.change).mapValues(\.count)
    for change in [CalibrationSet.Change.paraphrase, .owner, .date, .negation, .object] {
      #expect((changes[change] ?? 0) >= 6, "\(change) Item pairs")
    }
    // By construction only a paraphrase should pass.
    #expect(set.items.allSatisfy { $0.expected == ($0.change == .paraphrase) })
    #expect(set.answers.allSatisfy { $0.expected == ($0.change == .paraphrase) })
    #expect(Set(set.items.map(\.language)).isSuperset(of: [.english, .vietnamese]))
    #expect(set.items.allSatisfy { $0.gold != $0.predicted })
  }

  @Test func theHeldOutSplitIsLargeAndCoversEveryLanguageAndChange() throws {
    let set = try CalibrationSet.bundled(.heldOut)
    #expect(set.items.count >= 200)
    #expect(set.answers.count >= 40)
    let pairs =
      set.items.map { ($0.language, $0.change, $0.expected) }
      + set.answers.map { ($0.language, $0.change, $0.expected) }
    #expect(Set(pairs.map(\.0)) == Set(LanguageMix.allCases))
    #expect(Set(pairs.map(\.1)) == Set(CalibrationSet.Change.allCases))
    #expect(Set(pairs.map(\.2)) == [true, false])
  }

  @Test func calibrationAsksTheJudgeEveryPairOfItsSplitAndScoresItsAgreement() async throws {
    let set = try CalibrationSet.bundled(.tuning)
    let judge = KnownJudge(wrong: 3)

    let calibration = try await CalibrationSplit.tuning.calibrate(judge)

    #expect(calibration.split == .tuning)
    #expect(calibration.outcomes.count == set.items.count + set.answers.count)
    #expect(await judge.itemPairs.count == set.items.count)
    #expect(await judge.questions.count == set.answers.count)
    #expect(calibration.disagreements.count == 3)
    #expect(calibration.agreement.items == set.items.count + set.answers.count)
  }

  @Test func aJudgeThatKnowsTheAnswersPassesTheGateOnTheHeldOutSplit() async throws {
    let calibration = try await CalibrationSplit.heldOut.calibrate(KnownJudge())
    #expect(calibration.split == .heldOut)
    #expect(calibration.agreement.accuracy == 1)
    #expect(calibration.agreement.kappa == 1)
    #expect(calibration.agreement.passesGate)
    let failing = try await CalibrationSplit.heldOut.calibrate(
      KnownJudge(wrong: KnownJudge.belowTheGate))
    #expect(!failing.agreement.passesGate)
  }

  @Test func estimatesGiveNAndIntervalsInTotalAndPerTaskLanguageAndChange() async throws {
    let calibration = try await CalibrationSplit.tuning.calibrate(KnownJudge(wrong: 5))

    let estimates = calibration.estimates()

    let all = try #require(estimates.first)
    #expect(all.group == "all")
    #expect(all.n == calibration.outcomes.count)
    #expect(abs(all.accuracy - calibration.agreement.accuracy) < 1e-12)
    #expect(all.accuracyInterval.low <= all.accuracy && all.accuracy <= all.accuracyInterval.high)
    #expect(all.accuracyInterval.low < all.accuracyInterval.high)
    let kappa = try #require(all.kappa)
    let kappaInterval = try #require(all.kappaInterval)
    #expect(kappaInterval.low <= kappa && kappa <= kappaInterval.high)
    let groups = Set(estimates.map(\.group))
    #expect(groups.isSuperset(of: ["task item", "task answer", "language en", "language vi"]))
    #expect(groups.isSuperset(of: ["change paraphrase", "change owner", "change object"]))
    // Each partition covers every pair once.
    for prefix in ["task ", "language ", "change "] {
      #expect(
        estimates.filter { $0.group.hasPrefix(prefix) }.map(\.n).reduce(0, +) == all.n, "\(prefix)")
    }
    // A group with one expected answer has no kappa.
    #expect(estimates.first { $0.group == "change paraphrase" }?.kappa == nil)
    // The same verdicts give the same intervals.
    #expect(calibration.estimates() == estimates)
  }

  @Test func theTuningSplitListsEachDisagreementAndTheHeldOutSplitNone() async throws {
    let tuning = try await CalibrationSplit.tuning.calibrate(KnownJudge(wrong: 2))
    let tuningLines = EvalCommand.calibrationLines(tuning, disagreements: true)
    #expect(tuningLines.filter { $0.hasPrefix("  DISAGREES [") }.count == 2)
    #expect(tuningLines[0].contains("not the gate's split"))

    let heldOut = try await CalibrationSplit.heldOut.calibrate(KnownJudge(wrong: 2))
    let heldOutLines = EvalCommand.calibrationLines(heldOut, disagreements: true)
    #expect(heldOutLines[0].contains("held-out split"))
    #expect(heldOutLines[0].contains("golden gate"))
    #expect(!heldOutLines.contains { $0.contains("DISAGREES") })
    let texts = heldOut.outcomes.flatMap { [$0.first, $0.second] }
    for line in heldOutLines {
      #expect(!texts.contains { line.contains($0) }, "a held-out pair reached the output")
    }
  }
}

/// The held-out split stays held out from the judge's prompts (#68): no
/// prompt contains its text, and the code that builds a judge prompt never
/// loads it.
@Suite struct HeldOutGuardTests {
  private static let evalKit = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Sources/EvalKit", directoryHint: .isDirectory)

  @Test func onlyTheCalibrationSplitsNameTheHeldOutFile() {
    let found = FixtureGuardTests.mentions(
      [CalibrationSplit.heldOut.rawValue], inSwiftFilesUnder: [Self.evalKit])
    #expect(found == ["Calibration.swift mentions \(CalibrationSplit.heldOut.rawValue)"])
  }

  @Test func theJudgePromptCodeNeverLoadsTheHeldOutSplit() throws {
    let judge = try String(
      contentsOf: Self.evalKit.appending(path: "Judge/Judge.swift"), encoding: .utf8)
    for needle in [
      "heldOut", "judge-heldout", "CalibrationSet", "CalibrationSplit", "Calibration/",
    ] {
      #expect(!judge.contains(needle), "Judge.swift mentions \(needle)")
    }
  }

  @Test func noJudgePromptContainsAHeldOutPair() throws {
    let set = try CalibrationSet.bundled(.heldOut)
    let texts =
      set.items.flatMap { [$0.gold, $0.predicted] }
      + set.answers.flatMap { [$0.question, $0.answer] }
    for prompt in JudgePrompt.allCases {
      let text = try prompt.text()
      let leaked = texts.filter { $0.count > 12 && text.contains($0) }
      #expect(leaked.isEmpty, "\(prompt.rawValue) holds \(leaked.count) held-out texts")
    }
  }

  @Test func calibratingDefaultsToTheTuningSplit() throws {
    #expect(try CalibrateCommand([]).split == .tuning)
    #expect(try CalibrateCommand(["--split", "held-out"]).split == .heldOut)
    #expect(throws: CalibrateCommand.Usage.self) { try CalibrateCommand(["--split", "all"]) }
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
      func sameItem(gold: String, predicted: String) -> JudgeVerdict {
        JudgeVerdict(reason: "the owner changed", pass: false)
      }
      func answers(_ question: GoldQuestion, in note: String) -> JudgeVerdict {
        JudgeVerdict(reason: "", pass: false)
      }
      func adheres(_ check: AdherenceCheck) -> AdherenceVerdict {
        AdherenceVerdict(reason: "", present: false, pass: false)
      }
      func cost() -> Decimal { 0 }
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
      func sameItem(gold: String, predicted: String) -> JudgeVerdict {
        JudgeVerdict(reason: "same Item", pass: true)
      }
      func answers(_ question: GoldQuestion, in note: String) -> JudgeVerdict {
        JudgeVerdict(reason: "", pass: true)
      }
      func adheres(_ check: AdherenceCheck) -> AdherenceVerdict {
        AdherenceVerdict(reason: "", present: true, pass: true)
      }
      func cost() -> Decimal { 0 }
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

  @Test func aWordMostGoldItemsShareIsATopicWordAndQualifiesNoPair() async throws {
    let gold = Self.gold([
      GoldItem(kind: .keyPoint, text: "Photosynthesis needs light.", mustMention: ["light"]),
      GoldItem(kind: .keyPoint, text: "Photosynthesis happens in chloroplasts.", mustMention: []),
      GoldItem(kind: .keyPoint, text: "Photosynthesis makes sugar.", mustMention: []),
      GoldItem(kind: .term, text: "Stroma: fluid around the thylakoids.", mustMention: []),
    ])
    #expect(ItemEquivalence.topicWords(gold) == ["photosynthesis"])
    let predicted = [Scoring.item(.keyPoint, "Photosynthesis makes sugar from carbon dioxide.")]
    let judge = KnownJudge()

    _ = try await ItemEquivalence.judged(gold: gold, predicted: predicted, judge: judge)

    // Only the gold Item that shares a word besides the topic is judged.
    #expect(await judge.itemPairs.map { $0[0] } == ["Photosynthesis makes sugar."])
  }

  @Test func aTopicWordStillCountsWhenTheKeywordRuleNamesIt() {
    #expect(
      ItemEquivalence.worthJudging(
        "Photosynthesis needs light.", "Light drives photosynthesis.", mustMention: ["light"],
        topic: ["photosynthesis", "light"]))
    #expect(
      !ItemEquivalence.worthJudging(
        "Photosynthesis needs light.", "Light drives photosynthesis.", mustMention: [],
        topic: ["photosynthesis", "light"]))
  }

  @Test func aShortNoteHasNoTopicWords() {
    let gold = Self.gold([
      GoldItem(kind: .commitment, text: "Send Lan the deck.", mustMention: []),
      GoldItem(kind: .ask, text: "Send Lan the budget.", mustMention: []),
    ])
    #expect(ItemEquivalence.topicWords(gold).isEmpty)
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

/// Answers OpenAI Responses requests the way the documented API replies, with
/// one structured reply, and remembers every request.
actor ResponsesTransport: HTTPTransport {
  private let reply: String
  private(set) var requests: [URLRequest] = []

  init(reply: String) {
    self.reply = reply
  }

  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    guard request.url?.lastPathComponent == "responses" else { throw URLError(.unsupportedURL) }
    let body: [String: Any] = [
      "status": "completed",
      "output": [["type": "message", "content": [["type": "output_text", "text": reply]]]],
      "usage": [
        "input_tokens": 1_000_000, "input_tokens_details": ["cached_tokens": 0],
        "output_tokens": 0,
      ],
    ]
    guard
      let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw URLError(.badServerResponse) }
    return (try JSONSerialization.data(withJSONObject: body), response)
  }
}

@Suite struct OpenAIJudgeTests {
  private func verdictTransport(pass: Bool) -> ResponsesTransport {
    ResponsesTransport(reply: #"{"reason":"Same action and owner.","pass":\#(pass)}"#)
  }

  private func inputs(_ transport: ResponsesTransport) async throws -> [[String: Any]] {
    var bodies: [[String: Any]] = []
    for request in await transport.requests {
      let data = try #require(request.httpBody)
      bodies.append(try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]))
    }
    return bodies
  }

  @Test func theJudgeAsksItsModelUnderAStrictSchemaWithTheVersionedPrompt() async throws {
    let transport = verdictTransport(pass: true)
    let judge = OpenAIJudge(
      engine: OpenAIEngine(apiKey: "test", transport: transport), coin: { true })

    let verdict = try await judge.sameItem(gold: "Send Lan the deck.", predicted: "Deck to Lan.")

    #expect(verdict == JudgeVerdict(reason: "Same action and owner.", pass: true))
    let body = try #require(try await inputs(transport).first)
    #expect(body["model"] as? String == "gpt-6-luna")
    #expect(body["reasoning"] == nil)
    #expect(body["instructions"] as? String == (try JudgePrompt.item.text()))
    let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
    #expect(format["strict"] as? Bool == true)
    let schema = try #require(format["schema"] as? [String: Any])
    #expect(schema["required"] as? [String] == ["reason", "pass"])
    #expect(judge.model == ModelConfiguration.judge.id)
  }

  @Test func aJudgeCanBeToldNotToReason() async throws {
    let transport = verdictTransport(pass: true)
    let judge = OpenAIJudge(
      engine: OpenAIEngine(apiKey: "test", transport: transport), reasoningEffort: .off,
      coin: { true })

    _ = try await judge.sameItem(gold: "A", predicted: "B")

    let body = try #require(try await inputs(transport).first)
    #expect((body["reasoning"] as? [String: Any])?["effort"] as? String == "none")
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
    // 2M input tokens at gpt-6-luna's $0.10 per million.
    #expect(await judge.cost() == Decimal(string: "0.2"))
    let answer = try #require(try await inputs(transport).last)
    #expect(answer["instructions"] as? String == (try JudgePrompt.answer.text()))
    #expect(
      answer["input"] as? String
        == "Question: What?\nReference answer: The deck.\n\nNote:\n- Send the deck.")
  }

  @Test func aJudgeOnAnotherModelIsPricedAtThatModel() async throws {
    let transport = verdictTransport(pass: true)
    let judge = try InferenceSetup(
      key: "test", transport: transport, judgeModel: "gpt-5.4-mini"
    ).judge()
    var lines: [String] = []

    let exit = await (try CalibrateCommand(["--split", "tuning"])).run(
      makeJudge: { judge }, print: { lines.append($0) }, fail: { Issue.record("\($0)") })

    #expect(exit == 0)
    // 1M input tokens a request at gpt-5.4-mini's $0.75 per million.
    let cost = Decimal(await transport.requests.count) * Decimal(75) / 100
    #expect(await judge.cost() == cost)
    #expect(lines.last == "Judge cost          \(EvalCommand.dollars(cost))")
  }

  @Test func theAdherenceJudgeAnswersEachStepAndThePassFollowsFromThem() async throws {
    let transport = ResponsesTransport(
      reply:
        #"{"reason":"Present; 17 words, over the cap.","present":true,"saysNotDiscussed":false,"transcriptCovers":true,"onFocus":true,"followsInstructions":false}"#
    )
    let judge = OpenAIJudge(engine: OpenAIEngine(apiKey: "test", transport: transport))
    let check = AdherenceCheck(
      instructions: "Keep every line under ten words.",
      section: TemplateSection(heading: "Examples", focus: "Concrete examples."),
      transcript: "If coffee doubles in price, fewer cups are sold.",
      note: [NoteSection(heading: "Examples", text: "- A long line about coffee prices.")])

    let verdict = try await judge.adheres(check)

    #expect(
      verdict
        == AdherenceVerdict(reason: "Present; 17 words, over the cap.", present: true, pass: false))
    let body = try #require(try await inputs(transport).first)
    #expect(body["instructions"] as? String == (try JudgePrompt.adherence.text()))
    let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
    let schema = try #require(format["schema"] as? [String: Any])
    #expect(
      schema["required"] as? [String]
        == [
          "reason", "present", "saysNotDiscussed", "transcriptCovers", "onFocus",
          "followsInstructions",
        ])
  }

  @Test func everyPromptIsAVersionedFile() throws {
    for prompt in JudgePrompt.allCases {
      #expect(prompt.rawValue.contains(".v"))
      #expect(try !prompt.text().isEmpty)
    }
  }
}
