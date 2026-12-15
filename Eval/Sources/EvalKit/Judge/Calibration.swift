import Foundation

/// Pairs whose answer is known by construction, built from the dev scripts:
/// true paraphrases, and near-misses that change the owner, the date, the
/// negation or the object (ADR-0009). The judge is trusted for a golden run
/// only when it agrees with them (`Agreement.passesGate`).
public struct CalibrationSet: Codable, Hashable, Sendable {
  /// What a pair's second text changes from the first. Only a paraphrase
  /// should pass.
  public enum Change: String, Codable, CaseIterable, Sendable {
    case paraphrase, owner, date, negation, object

    public var shouldPass: Bool { self == .paraphrase }
  }

  /// A gold Item and a prediction that is or is not the same Item.
  public struct ItemPair: Codable, Hashable, Sendable {
    public let gold: String
    public let predicted: String
    public let change: Change
  }

  /// A gold question and a Note that does or does not give its answer.
  public struct AnswerPair: Codable, Hashable, Sendable {
    public let question: String
    public let answer: String
    public let note: String
    public let change: Change
  }

  public let version: Int
  public let items: [ItemPair]
  public let answers: [AnswerPair]

  public static let fileName = "judge-calibration.v1"

  /// The committed set, bundled with EvalKit.
  public static func bundled() throws -> CalibrationSet {
    guard
      let url = Bundle.module.url(
        forResource: fileName, withExtension: "json", subdirectory: "Calibration")
    else { throw MissingCalibrationSet() }
    return try JSONDecoder().decode(CalibrationSet.self, from: Data(contentsOf: url))
  }

  public struct MissingCalibrationSet: Error, CustomStringConvertible {
    public var description: String { "the judge calibration set is missing from EvalKit" }
  }

  /// Asks `judge` about every pair and scores its agreement with the known
  /// answers.
  public func calibrate(_ judge: any Judge) async throws -> Calibration {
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
          task: .item, change: pair.change, first: pair.gold, second: pair.predicted,
          verdict: verdict)
      }
      + zip(answers, answerVerdicts).map { pair, verdict in
        Calibration.Outcome(
          task: .answer, change: pair.change, first: "\(pair.question) → \(pair.answer)",
          second: pair.note, verdict: verdict)
      }
    return Calibration(outcomes: outcomes)
  }
}

/// The judge's verdicts on the calibration set.
public struct Calibration: Hashable, Sendable {
  public enum Task: String, Codable, Sendable { case item, answer }

  public struct Outcome: Hashable, Sendable {
    public let task: Task
    public let change: CalibrationSet.Change
    public let first: String
    public let second: String
    public let verdict: JudgeVerdict

    public var agrees: Bool { verdict.pass == change.shouldPass }
  }

  public let outcomes: [Outcome]

  public var agreement: Agreement { Self.agreement(outcomes) }

  /// Agreement on the pairs of one change, keyed by its raw value.
  public var agreementByChange: [String: Agreement] {
    Dictionary(grouping: outcomes, by: \.change.rawValue).mapValues(Self.agreement)
  }

  /// The judge's verdicts against the known answers, pair by pair.
  static func agreement(_ outcomes: [Outcome]) -> Agreement {
    Agreement(
      pairs: outcomes.map { (reference: $0.change.shouldPass, rated: $0.verdict.pass) })
  }

  public var disagreements: [Outcome] { outcomes.filter { !$0.agrees } }
}

extension Agreement {
  /// The least accuracy and kappa a golden run accepts of the judge on the
  /// calibration set (ADR-0009).
  public static let minimumAccuracy = 0.9
  public static let minimumKappa = 0.8

  /// Whether a golden run may use the judge.
  public var passesGate: Bool {
    accuracy >= Self.minimumAccuracy && kappa >= Self.minimumKappa
  }
}
