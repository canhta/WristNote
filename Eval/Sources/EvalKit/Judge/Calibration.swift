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
    public let verdict: Verdict

    public var agrees: Bool { verdict.pass == change.shouldPass }
  }

  public let outcomes: [Outcome]

  public var agreement: Agreement {
    Agreement(outcomes.map { (expected: $0.change.shouldPass, judged: $0.verdict.pass) })
  }

  /// Agreement on the pairs of one change, keyed by its raw value.
  public var agreementByChange: [String: Agreement] {
    Dictionary(grouping: outcomes, by: \.change.rawValue).mapValues {
      Agreement($0.map { (expected: $0.change.shouldPass, judged: $0.verdict.pass) })
    }
  }

  public var disagreements: [Outcome] { outcomes.filter { !$0.agrees } }
}

/// How often a judge agrees with known answers: accuracy and Cohen's kappa,
/// which discounts the agreement chance alone would give.
public struct Agreement: Codable, Hashable, Sendable {
  /// Both say pass.
  public let bothPass: Int
  /// Both say fail.
  public let bothFail: Int
  /// The judge passes a pair that should fail.
  public let falsePass: Int
  /// The judge fails a pair that should pass.
  public let falseFail: Int

  /// The least accuracy and kappa a golden run accepts (ADR-0009).
  public static let minimumAccuracy = 0.9
  public static let minimumKappa = 0.8

  public init(bothPass: Int, bothFail: Int, falsePass: Int, falseFail: Int) {
    self.bothPass = bothPass
    self.bothFail = bothFail
    self.falsePass = falsePass
    self.falseFail = falseFail
  }

  public init(_ labels: [(expected: Bool, judged: Bool)]) {
    self.init(
      bothPass: labels.filter { $0.expected && $0.judged }.count,
      bothFail: labels.filter { !$0.expected && !$0.judged }.count,
      falsePass: labels.filter { !$0.expected && $0.judged }.count,
      falseFail: labels.filter { $0.expected && !$0.judged }.count)
  }

  public var pairs: Int { bothPass + bothFail + falsePass + falseFail }

  public var accuracy: Double {
    pairs == 0 ? 0 : Double(bothPass + bothFail) / Double(pairs)
  }

  /// Cohen's kappa: (observed − chance) / (1 − chance), where chance is the
  /// agreement two raters with these pass rates would reach at random. When
  /// chance is certain (one label throughout) it is 1 for full agreement and
  /// 0 otherwise.
  public var kappa: Double {
    guard pairs > 0 else { return 0 }
    let n = Double(pairs)
    let observed = accuracy
    let expectedPass = Double(bothPass + falseFail) / n
    let judgedPass = Double(bothPass + falsePass) / n
    let chance = expectedPass * judgedPass + (1 - expectedPass) * (1 - judgedPass)
    guard chance < 1 else { return observed == 1 ? 1 : 0 }
    return (observed - chance) / (1 - chance)
  }

  /// Whether a golden run may use the judge.
  public var passesGate: Bool {
    accuracy >= Self.minimumAccuracy && kappa >= Self.minimumKappa
  }
}
