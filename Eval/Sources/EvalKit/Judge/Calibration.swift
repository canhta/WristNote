import Foundation

/// The two calibration splits (ADR-0009). Judge prompts are tuned on the
/// tuning split only. The gate runs on the held-out split only, which an
/// author who never saw the judge prompts wrote, and whose pairs nobody
/// tuning a prompt reads: Eval prints only its aggregates.
public enum CalibrationSplit: String, CaseIterable, Codable, Sendable {
  /// 42 Item and 12 answer pairs built from the dev scripts; judge-item.v1
  /// was tuned to v2 on them.
  case tuning = "judge-tuning.v1"
  /// The gate's split.
  case heldOut = "judge-heldout.v1"

  public var name: String {
    switch self {
    case .tuning: "tuning"
    case .heldOut: "held-out"
    }
  }

  /// The file of this split's template-adherence pairs (#77).
  public var adherenceFile: String {
    switch self {
    case .tuning: "templates-tuning.v1"
    case .heldOut: "templates-heldout.v1"
    }
  }

  /// Asks `judge` about every pair of this split.
  public func calibrate(_ judge: any Judge) async throws -> Calibration {
    try await CalibrationSet.bundled(self).calibrate(judge, split: self)
  }

  /// Asks `judge` about every template-adherence pair of this split. The
  /// held-out split is validated first: a malformed one is refused.
  public func calibrateAdherence(_ judge: any Judge) async throws -> AdherenceCalibration {
    let set = try AdherenceSet.bundled(self)
    if self == .heldOut { try set.validate() }
    return try await set.calibrate(judge, split: self)
  }
}

/// Pairs whose answer is known by construction: true paraphrases, and
/// near-misses that change the owner, the date, a number, the negation, the
/// scope or the object. The judge is trusted for a golden run only when it
/// agrees with the held-out split (`Agreement.passesGate`).
public struct CalibrationSet: Codable, Hashable, Sendable {
  /// What a pair's second text changes from the first.
  public enum Change: String, Codable, CaseIterable, Sendable {
    case paraphrase, owner, date, number, negation, scope, object
  }

  /// A gold Item and a prediction that is or is not the same Item.
  public struct ItemPair: Codable, Hashable, Sendable {
    public let gold: String
    public let predicted: String
    public let change: Change
    /// Whether the judge should pass the pair.
    public let expected: Bool
    public let language: LanguageMix
  }

  /// A gold question and a Note that does or does not give its answer.
  public struct AnswerPair: Codable, Hashable, Sendable {
    public let question: String
    public let answer: String
    public let note: String
    public let change: Change
    public let expected: Bool
    public let language: LanguageMix
  }

  public let version: Int
  public let items: [ItemPair]
  public let answers: [AnswerPair]

  /// The split, bundled with EvalKit.
  public static func bundled(_ split: CalibrationSplit) throws -> CalibrationSet {
    guard
      let url = Bundle.module.url(
        forResource: split.rawValue, withExtension: "json", subdirectory: "Calibration")
    else { throw MissingCalibrationSet(split: split) }
    return try JSONDecoder().decode(CalibrationSet.self, from: Data(contentsOf: url))
  }

  public struct MissingCalibrationSet: Error, CustomStringConvertible {
    public let split: CalibrationSplit
    public var description: String {
      "the \(split.name) judge calibration split (\(split.rawValue).json) is missing from EvalKit"
    }
  }

  /// Asks `judge` about every pair and scores its agreement with the known
  /// answers.
  public func calibrate(_ judge: any Judge, split: CalibrationSplit) async throws -> Calibration {
    let itemVerdicts = try await Judging.each(items) { pair in
      try await judge.sameItem(gold: pair.gold, predicted: pair.predicted)
    }
    let answerVerdicts = try await Judging.each(answers) { pair in
      try await judge.answers(
        GoldQuestion(question: pair.question, answer: pair.answer), in: pair.note)
    }
    let outcomes =
      zip(items, itemVerdicts).map { pair, verdict in
        Calibration.Outcome(
          task: .item, change: pair.change, language: pair.language, expected: pair.expected,
          first: pair.gold, second: pair.predicted, verdict: verdict)
      }
      + zip(answers, answerVerdicts).map { pair, verdict in
        Calibration.Outcome(
          task: .answer, change: pair.change, language: pair.language, expected: pair.expected,
          first: "\(pair.question) → \(pair.answer)", second: pair.note, verdict: verdict)
      }
    return Calibration(split: split, outcomes: outcomes)
  }
}

/// The judge's verdicts on one calibration split.
public struct Calibration: Hashable, Sendable {
  public enum Task: String, Codable, CaseIterable, Sendable { case item, answer }

  public struct Outcome: Hashable, Sendable {
    public let task: Task
    public let change: CalibrationSet.Change
    public let language: LanguageMix
    public let expected: Bool
    public let first: String
    public let second: String
    public let verdict: JudgeVerdict

    public var agrees: Bool { verdict.pass == expected }
  }

  public let split: CalibrationSplit
  public let outcomes: [Outcome]

  public var agreement: Agreement { Self.agreement(outcomes) }

  /// The judge's verdicts against the known answers, pair by pair.
  static func agreement(_ outcomes: [Outcome]) -> Agreement {
    Agreement(pairs: outcomes.map { (reference: $0.expected, rated: $0.verdict.pass) })
  }

  public var disagreements: [Outcome] { outcomes.filter { !$0.agrees } }

  /// Accuracy and kappa with 95% bootstrap intervals: in total, then per
  /// task, per language and per change, each group that has pairs.
  public func estimates(_ bootstrap: Bootstrap = .standard) -> [AgreementEstimate] {
    var groups: [(String, [Outcome])] = [("all", outcomes)]
    for task in Calibration.Task.allCases {
      groups.append(("task \(task.rawValue)", outcomes.filter { $0.task == task }))
    }
    for language in LanguageMix.allCases {
      groups.append(("language \(language.rawValue)", outcomes.filter { $0.language == language }))
    }
    for change in CalibrationSet.Change.allCases {
      groups.append(("change \(change.rawValue)", outcomes.filter { $0.change == change }))
    }
    return groups.filter { !$0.1.isEmpty }.map {
      AgreementEstimate(
        $0.0, $0.1.map { (reference: $0.expected, rated: $0.verdict.pass) }, bootstrap)
    }
  }
}

/// Agreement on one group of calibration pairs, with 95% percentile
/// bootstrap intervals over pairs.
public struct AgreementEstimate: Codable, Hashable, Sendable {
  public let group: String
  /// Pairs in the group.
  public let n: Int
  public let accuracy: Double
  public let accuracyInterval: ConfidenceInterval
  /// `nil` when every pair in the group has the same expected answer (a
  /// group of paraphrases, say): kappa needs both answers to mean anything.
  public let kappa: Double?
  public let kappaInterval: ConfidenceInterval?

  init(_ group: String, _ pairs: [(reference: Bool, rated: Bool)], _ bootstrap: Bootstrap) {
    self.group = group
    n = pairs.count
    let agreement = Agreement(pairs: pairs)
    accuracy = agreement.accuracy
    let resamples = bootstrap.samples(of: pairs.count).map { sample in
      Agreement(pairs: sample.map { pairs[$0] })
    }
    accuracyInterval =
      bootstrap.interval(of: resamples.map(\.accuracy))
      ?? ConfidenceInterval(low: accuracy, high: accuracy)
    let bothAnswers = Set(pairs.map(\.reference)).count == 2
    kappa = bothAnswers ? agreement.kappa : nil
    kappaInterval = bothAnswers ? bootstrap.interval(of: resamples.map(\.kappa)) : nil
  }
}

extension Agreement {
  /// The least accuracy and kappa a golden run accepts of the judge on the
  /// held-out split (ADR-0009).
  public static let minimumAccuracy = 0.9
  public static let minimumKappa = 0.8

  /// Whether a golden run may use the judge.
  public var passesGate: Bool {
    accuracy >= Self.minimumAccuracy && kappa >= Self.minimumKappa
  }
}
