import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// Reports built from fixtures that are right or wrong by construction, so a
/// metric's value and its uncertainty are known.
enum StatFixture {
  static let usage = Usage(audioSeconds: 60, tokensByModel: [:])

  /// One scored fixture of `seconds`: its Note holds the gold Commitment when
  /// `right`, and nothing when not (a missed Commitment, a critical error).
  static func result(
    _ name: String, right: Bool, seconds: Double = 60, mode: Mode = .memo,
    language: LanguageMix = .english, condition: Condition = .clean, elapsed: Duration = .seconds(1)
  ) -> FixtureResult {
    var gold = EvalFixture.gold(
      commitment: "Send Lan the deck.", mustMention: ["lan", "deck"], mode: mode,
      language: language)
    gold.condition = condition
    gold.transcript = [ReferenceLine(language: .english, text: "I will send Lan the deck.")]
    let draft =
      right
      ? EvalFixture.draft(commitment: "Send Lan the deck.")
      : NoteDraft(title: "t", oneLiner: "o", mode: .memo, items: [], segments: [])
    let score = FixtureScore(
      transcription: TranscriptionScore(
        reference: gold.transcript, hypothesis: "I will Send Lan the deck.", entities: []),
      endToEnd: ExtractionScore(
        draft: draft, gold: gold, equivalence: .keywords(gold: gold, predicted: draft.items)),
      onReference: ExtractionScore(
        draft: draft, gold: gold, equivalence: .keywords(gold: gold, predicted: draft.items)),
      recordingSeconds: seconds)
    return FixtureResult(
      name: name, mode: mode, language: language, condition: condition,
      outcome: .scored(
        FixtureResult.Scored(
          score: score, gold: gold, draft: draft, referenceDraft: draft, markContexts: [],
          usage: usage, cost: 0,
          referenceCost: 0, referenceUsage: usage)),
      elapsed: elapsed)
  }

  /// A fixture the Engine failed on, with `error`.
  static func failure(
    _ name: String, error: String, mode: Mode = .meeting, elapsed: Duration = .seconds(1)
  ) -> FixtureResult {
    FixtureResult(
      name: name, mode: mode, language: .english, condition: .clean, outcome: .failed(error),
      elapsed: elapsed)
  }

  /// A run where every fixture `memo-<i>` of `count` failed with `error`.
  static func failureRun(_ count: Int, error: String) -> RunReport {
    RunReport(results: (0..<count).map { failure("memo-\($0)", error: error, mode: .memo) })
  }

  /// A run where fixture `memo-<i>` is right when `rights[i]`.
  static func run(_ rights: [Bool]) -> RunReport {
    RunReport(
      results: rights.enumerated().map { index, right in
        result("memo-\(index)", right: right)
      })
  }

  static func report(_ runs: [[Bool]]) -> EvalReport {
    EvalReport(runs: runs.map(run))
  }
}

@Suite struct BootstrapTests {
  @Test func theSameSeedDrawsTheSameResamples() {
    let first = Bootstrap(resamples: 5, seed: 7).samples(of: 10)
    let again = Bootstrap(resamples: 5, seed: 7).samples(of: 10)
    let other = Bootstrap(resamples: 5, seed: 8).samples(of: 10)
    #expect(first == again)
    #expect(first != other)
    #expect(first.allSatisfy { $0.count == 10 && $0.allSatisfy { (0..<10).contains($0) } })
  }

  @Test func percentilesInterpolateBetweenNeighbours() {
    let sorted = [1.0, 2, 3, 4, 5]
    #expect(Bootstrap.quantile(0, of: sorted) == 1)
    #expect(Bootstrap.quantile(1, of: sorted) == 5)
    #expect(Bootstrap.quantile(0.5, of: sorted) == 3)
    #expect(Bootstrap.quantile(0.125, of: sorted) == 1.5)
  }

  @Test func standardDeviationUsesNMinusOne() {
    #expect(abs(Bootstrap.standardDeviation(of: [2, 4, 4, 4, 5, 5, 7, 9]) - 2.138_089_9) < 1e-6)
    #expect(Bootstrap.standardDeviation(of: [3]) == 0)
    #expect(Bootstrap.standardDeviation(of: []) == 0)
  }

  @Test func theIntervalOfAConstantMetricIsAPoint() throws {
    let report = StatFixture.report([[true, true, true, true]])
    let estimate = try #require(report.estimate(of: .commitmentRecall))
    #expect(estimate.mean == 1)
    #expect(estimate.interval == ConfidenceInterval(low: 1, high: 1))
    #expect(estimate.standardError == 0)
    #expect(estimate.minimumDetectableDifference == 0)
  }

  @Test func theMeanIsTheMeanOfTheRunsAndTheIntervalHoldsIt() throws {
    let report = StatFixture.report([
      [true, true, false, false], [true, false, false, false], [true, true, true, false],
    ])
    let estimate = try #require(report.estimate(of: .commitmentRecall))
    let spread = try #require(report.spread(of: .commitmentRecall))
    #expect(estimate.mean == spread.mean)
    #expect(abs(estimate.mean - 0.5) < 1e-9)
    #expect(estimate.interval.low < estimate.mean && estimate.mean < estimate.interval.high)
    #expect(estimate.interval.low >= 0 && estimate.interval.high <= 1)
    #expect(estimate.runs == 3 && estimate.fixtures == 4)
  }

  @Test func theIntervalNarrowsWithMoreFixtures() throws {
    let few = StatFixture.report([[true, false, true, false]])
    let many = StatFixture.report([(0..<40).map { $0 % 2 == 0 }])
    let wide = try #require(few.estimate(of: .commitmentRecall)).interval
    let narrow = try #require(many.estimate(of: .commitmentRecall)).interval
    #expect(narrow.high - narrow.low < wide.high - wide.low)
  }

  @Test func theIntervalOfAKnownProportionMatchesTheBinomialSpread() throws {
    // 30 of 60 fixtures right: standard error sqrt(.25 / 60) = 0.0645.
    let report = StatFixture.report([(0..<60).map { $0 < 30 }])
    let estimate = try #require(report.estimate(of: .commitmentRecall))
    #expect(abs(estimate.standardError - 0.0645) < 0.01)
    #expect(abs(estimate.interval.low - (0.5 - 1.96 * 0.0645)) < 0.03)
    #expect(abs(estimate.interval.high - (0.5 + 1.96 * 0.0645)) < 0.03)
  }

  @Test func runToRunVarianceIsTheVarianceOfTheRuns() throws {
    let report = StatFixture.report([
      [true, true, true, true], [true, true, false, false], [true, false, false, false],
    ])
    let spread = try #require(report.spread(of: .commitmentRecall))
    #expect(spread.perRun == [1, 0.5, 0.25])
    #expect(abs(spread.variance - 0.145_833_333) < 1e-6)
    #expect(abs(spread.standardDeviation - spread.variance.squareRoot()) < 1e-12)
    #expect(RunSpread([0.7], higherIsBetter: true).variance == 0)
  }

  @Test func aMetricThatAppliesToNoFixtureHasNoEstimate() {
    let report = StatFixture.report([[true, false]])
    #expect(report.estimate(of: .syllableErrorRate) == nil)
    #expect(EvalReport(runs: []).estimates().isEmpty)
  }

  @Test func aGroupIsBootstrappedOnItsOwnFixtures() throws {
    let results =
      [StatFixture.result("memo-a", right: true), StatFixture.result("meeting-a", right: false)]
    let report = EvalReport(runs: [RunReport(results: results)])
    #expect(try #require(report.estimate(of: .commitmentRecall, group: "memo")).mean == 1)
    #expect(try #require(report.estimate(of: .commitmentRecall, group: "meeting")).mean == 0)
  }
}

@Suite struct PairedComparisonTests {
  @Test func aSystemThatIsRightOnEveryFixtureBeatsOneThatIsNot() throws {
    let a = StatFixture.report([(0..<20).map { $0 < 8 }])
    let b = StatFixture.report([(0..<20).map { _ in true }])
    let comparison = try a.compare(to: b, metrics: [.commitmentRecall, .criticalErrorsPerHour])
    let recall = try #require(comparison.comparisons.first { $0.metric == .commitmentRecall })
    #expect(abs(recall.difference - 0.6) < 1e-9)
    #expect(recall.interval.excludesZero)
    #expect(recall.verdict == .better(.b))
    let critical = try #require(
      comparison.comparisons.first { $0.metric == .criticalErrorsPerHour })
    #expect(critical.a > critical.b)
    #expect(critical.verdict == .better(.b))
    #expect(comparison.fixtures == 20)
  }

  @Test func aLowerNumberWinsWhereLowerIsBetter() throws {
    let a = StatFixture.report([(0..<20).map { _ in true }])
    let b = StatFixture.report([(0..<20).map { $0 < 8 }])
    let comparison = try a.compare(to: b, metrics: [.criticalErrorsPerHour])
    #expect(comparison.comparisons[0].verdict == .better(.a))
    #expect(comparison.comparisons[0].difference > 0)
  }

  @Test func identicalSystemsShowNoDetectableDifference() throws {
    let rights = (0..<20).map { $0 % 3 != 0 }
    let comparison = try StatFixture.report([rights]).compare(
      to: StatFixture.report([rights]), metrics: [.commitmentRecall])
    #expect(comparison.comparisons[0].difference == 0)
    #expect(comparison.comparisons[0].verdict == .noDetectableDifference)
  }

  @Test func aSmallDifferenceOnFewFixturesIsNotCalledReal() throws {
    let a = StatFixture.report([[true, true, false, false, true, false, true, false]])
    let b = StatFixture.report([[true, true, false, false, true, false, true, true]])
    let comparison = try a.compare(to: b, metrics: [.commitmentRecall])
    #expect(comparison.comparisons[0].difference > 0)
    #expect(comparison.comparisons[0].verdict == .noDetectableDifference)
  }

  @Test func pairingKeepsTheFixturesTheTwoSystemsShare() throws {
    let a = StatFixture.report([[true, true, true]])
    let b = EvalReport(runs: [
      RunReport(results: [
        StatFixture.result("memo-1", right: true), StatFixture.result("memo-9", right: false),
      ])
    ])
    #expect(try a.compare(to: b).fixtures == 1)
    let none = EvalReport(runs: [RunReport(results: [StatFixture.result("memo-x", right: true)])])
    #expect(throws: NoSharedFixtures.self) { try a.compare(to: none) }
  }

  @Test func theMinimumDetectableDifferenceIsTheZScoresTimesTheStandardError() {
    #expect(abs(DetectableDifference.minimum(standardError: 0.1) - 0.280_158_5) < 1e-6)
    #expect(DetectableDifference.minimum(standardError: 0) == 0)
  }

  @Test func aSetOfMoreFixturesResolvesASmallerDifference() throws {
    func minimum(_ fixtures: Int) throws -> Double {
      let rights = (0..<fixtures).map { $0 % 2 == 0 }
      return try #require(StatFixture.report([rights]).estimate(of: .commitmentRecall))
        .minimumDetectableDifference
    }
    #expect(try minimum(40) < minimum(10))
    // 2.8016 · sqrt(2) · sqrt(.25 / 40) is about 0.31.
    #expect(abs(try minimum(40) - 0.31) < 0.06)
  }

  @Test func aPairedComparisonCarriesTheMinimumDetectableDifference() throws {
    let a = StatFixture.report([(0..<20).map { $0 % 2 == 0 }])
    let b = StatFixture.report([(0..<20).map { $0 % 3 != 0 }])
    let comparison = try #require(
      try a.compare(to: b, metrics: [.commitmentRecall]).comparisons.first)
    #expect(
      comparison.minimumDetectableDifference
        == DetectableDifference.minimum(standardError: comparison.standardError))
    #expect(comparison.minimumDetectableDifference > 0)
  }

  @Test func aComparisonThatLostRunsNamesNoWinnerAndCountsThemPerSystem() throws {
    let a = StatFixture.report([(0..<20).map { _ in true }, (0..<20).map { _ in true }])
    var lossy = StatFixture.run((0..<20).map { $0 < 8 })
    lossy = RunReport(
      results: lossy.results.filter { $0.name != "memo-0" && $0.name != "memo-1" }
        + [
          StatFixture.failure("memo-0", error: "rateLimited"),
          StatFixture.failure("memo-1", error: "rateLimited"),
        ])
    let b = EvalReport(runs: [lossy, StatFixture.failureRun(20, error: "rateLimited")])
    let comparison = try a.compare(to: b, metrics: [.commitmentRecall])
    #expect(comparison.lostRunsA == 0)
    #expect(comparison.lostRunsB == 22)
    #expect(comparison.comparisons.allSatisfy { $0.verdict == .runsLost })
  }

  @Test func theGateFindsNoAbsenceOfRegressionWhenRunsWereLost() throws {
    let a = StatFixture.report([(0..<20).map { _ in true }])
    let b = EvalReport(runs: [
      RunReport(
        results: StatFixture.run((0..<20).map { _ in true }).results.dropLast()
          + [StatFixture.failure("memo-19", error: "rateLimited")])
    ])
    let check = try TemplatesGate.regressionCheck("No regression", from: a, to: b)
    #expect(!check.passed)
    #expect(check.details.contains { $0.contains("1 fixture run lost (B)") })
  }

  @Test func theSameSeedGivesTheSameComparison() throws {
    let a = StatFixture.report([[true, false, true, false, true, false]])
    let b = StatFixture.report([[true, true, true, false, true, true]])
    #expect(try a.compare(to: b) == a.compare(to: b))
  }
}

@Suite struct AgreementTests {
  @Test func perfectAgreementIsKappaOne() throws {
    let agreement = try #require(
      Agreement(reference: [true, false, true, false], rated: [true, false, true, false]))
    #expect(agreement.accuracy == 1)
    #expect(agreement.kappa == 1)
  }

  @Test func agreementNoBetterThanChanceIsKappaZero() throws {
    let agreement = try #require(
      Agreement(reference: [true, true, false, false], rated: [true, false, true, false]))
    #expect(agreement.accuracy == 0.5)
    #expect(abs(agreement.kappa) < 1e-12)
  }

  @Test func totalDisagreementIsKappaMinusOne() throws {
    let agreement = try #require(
      Agreement(reference: [true, false, true, false], rated: [false, true, false, true]))
    #expect(agreement.accuracy == 0)
    #expect(abs(agreement.kappa + 1) < 1e-12)
  }

  @Test func kappaIsTheTextbookValue() throws {
    // 20 yes/yes, 5 yes/no, 10 no/yes, 15 no/no: p_o .7, p_e .5, kappa .4.
    let reference =
      Array(repeating: true, count: 25) + Array(repeating: false, count: 25)
    let rated =
      Array(repeating: true, count: 20) + Array(repeating: false, count: 5)
      + Array(repeating: true, count: 10) + Array(repeating: false, count: 15)
    let agreement = try #require(Agreement(reference: reference, rated: rated))
    #expect(abs(agreement.accuracy - 0.7) < 1e-12)
    #expect(abs(agreement.expected - 0.5) < 1e-12)
    #expect(abs(agreement.kappa - 0.4) < 1e-12)
  }

  @Test func skewedLabelsMakeAccuracyFlatterKappa() throws {
    // Nine in ten are "same"; a rater that always says "same" is 90% accurate and no better than chance.
    let reference = Array(repeating: true, count: 9) + [false]
    let rated = Array(repeating: true, count: 10)
    let agreement = try #require(Agreement(reference: reference, rated: rated))
    #expect(agreement.accuracy == 0.9)
    #expect(abs(agreement.kappa) < 1e-12)
  }

  @Test func labelsOfAnyHashableTypeAndDifferingLengthsAreHandled() throws {
    #expect(Agreement(reference: ["a", "b"], rated: ["a"]) == nil)
    let empty = try #require(Agreement(reference: [Int](), rated: []))
    #expect(empty.accuracy == 1 && empty.kappa == 1)
    let one = try #require(Agreement(reference: ["x", "x"], rated: ["x", "x"]))
    #expect(one.kappa == 1)
  }
}
