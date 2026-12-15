import Foundation

/// A deterministic random generator (SplitMix64), so a bootstrap prints the
/// same interval every time it runs on the same scores.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
  private var state: UInt64

  public init(seed: UInt64) { state = seed }

  public mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

/// A 95% interval from a bootstrap.
public struct ConfidenceInterval: Codable, Hashable, Sendable {
  public let low: Double
  public let high: Double

  public init(low: Double, high: Double) {
    self.low = low
    self.high = high
  }

  public var excludesZero: Bool { low > 0 || high < 0 }
}

/// How a bootstrap resamples (ADR-0009): the cluster is the Recording, so a
/// resample draws whole fixtures with replacement and keeps every run of each
/// one. Percentile intervals, as Bisani and Ney use for ASR.
public struct Bootstrap: Hashable, Sendable {
  public static let standard = Bootstrap(resamples: 2_000, seed: 1)

  /// Resamples drawn.
  public let resamples: Int
  public let seed: UInt64
  /// The tail left out of each end: 0.025 gives a 95% interval.
  public let tail = 0.025

  public init(resamples: Int, seed: UInt64) {
    self.resamples = max(resamples, 1)
    self.seed = seed
  }

  /// The fixtures to draw in each resample, `count` of them from `fixtures`.
  func samples(of fixtures: Int) -> [[Int]] {
    guard fixtures > 0 else { return [] }
    var generator = SeededGenerator(seed: seed)
    return (0..<resamples).map { _ in
      (0..<fixtures).map { _ in Int.random(in: 0..<fixtures, using: &generator) }
    }
  }

  func interval(of values: [Double]) -> ConfidenceInterval? {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return nil }
    return ConfidenceInterval(
      low: Self.quantile(tail, of: sorted), high: Self.quantile(1 - tail, of: sorted))
  }

  /// The `fraction` quantile of `sorted`, interpolating between neighbours.
  static func quantile(_ fraction: Double, of sorted: [Double]) -> Double {
    guard sorted.count > 1 else { return sorted.first ?? 0 }
    let position = fraction * Double(sorted.count - 1)
    let below = Int(position.rounded(.down))
    let above = min(below + 1, sorted.count - 1)
    return sorted[below] + (sorted[above] - sorted[below]) * (position - Double(below))
  }

  static func standardDeviation(of values: [Double]) -> Double {
    guard values.count > 1 else { return 0 }
    let mean = values.reduce(0, +) / Double(values.count)
    let squares = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +)
    return (squares / Double(values.count - 1)).squareRoot()
  }
}

/// The scores of one set of fixtures, by run and by fixture: what a bootstrap
/// resamples. A fixture that failed in a run has no score there.
struct ScoreTable: Sendable {
  let names: [String]
  /// `runs[run][fixture]`, aligned with `names`.
  let runs: [[FixtureScore?]]

  /// The report's fixtures, or just `names` when given, in name order. Only
  /// those of one kind of fixture when `group` is given.
  init(_ report: EvalReport, names: [String]? = nil, group: String? = nil) {
    let chosen =
      names
      ?? Set(report.runs.flatMap(\.results).map(\.name)).sorted()
    let names = chosen.filter { group == nil || RunReport.group(of: $0) == group }
    self.names = names
    runs = report.runs.map { run in
      let byName = Dictionary(
        run.results.map { ($0.name, $0.scored?.score) }, uniquingKeysWith: { first, _ in first })
      return names.map { byName[$0] ?? nil }
    }
  }

  /// `metric` over the fixtures at `sample` (repeats allowed), averaged over
  /// the runs that have a value: for the whole table, exactly what
  /// `EvalReport.spread` takes the mean of.
  func values(_ metrics: [Metric], over sample: [Int]) -> [Metric: Double] {
    let totals = runs.map { run in RunTotals(sample.compactMap { run[$0] }) }
    var values: [Metric: Double] = [:]
    for metric in metrics {
      let perRun = totals.compactMap { metric.value(in: $0) }
      if !perRun.isEmpty { values[metric] = perRun.reduce(0, +) / Double(perRun.count) }
    }
    return values
  }

  var everyFixture: [Int] { Array(names.indices) }
}
