import Foundation

/// One of the two systems in a comparison.
public enum Side: String, Codable, Hashable, Sendable {
  case a
  case b
}

/// What a paired comparison of one metric says.
public enum Verdict: Codable, Hashable, Sendable {
  case better(Side)
  /// The interval of the difference holds zero.
  case noDetectableDifference
}

/// One metric of system A against system B, on the same fixtures.
public struct PairedComparison: Codable, Hashable, Sendable {
  public let metric: Metric
  public let a: Double
  public let b: Double
  /// B minus A.
  public let difference: Double
  /// A percentile bootstrap of B minus A over the same resampled fixtures.
  public let interval: ConfidenceInterval
  public let standardError: Double
  /// The smallest difference these fixtures would resolve: what a difference
  /// smaller than this cannot be told from noise.
  public let minimumDetectableDifference: Double
  /// A winner only when `interval` excludes zero.
  public let verdict: Verdict

  init(
    metric: Metric, a: Double, b: Double, interval: ConfidenceInterval, standardError: Double
  ) {
    self.metric = metric
    self.a = a
    self.b = b
    difference = b - a
    self.interval = interval
    self.standardError = standardError
    minimumDetectableDifference = DetectableDifference.minimum(standardError: standardError)
    verdict =
      interval.excludesZero
      ? .better((b - a > 0) == metric.higherIsBetter ? .b : .a) : .noDetectableDifference
  }
}

/// Two systems' runs of the same fixtures, compared metric by metric.
public struct Comparison: Codable, Hashable, Sendable {
  /// Fixtures both systems ran, the cluster the bootstrap resamples.
  public let fixtures: Int
  public let runsA: Int
  public let runsB: Int
  public let bootstrap: Int
  public let comparisons: [PairedComparison]
}

/// The two reports share no fixture to pair.
public struct NoSharedFixtures: Error, CustomStringConvertible {
  public var description: String { "the two runs share no fixture to compare" }
}

extension Metric {
  /// The numbers a decision rests on (ADR-0009).
  public static let headline: [Metric] = [
    .criticalErrorsPerHour, .itemF1, .commitmentRecall, .unsupportedItemRate, .wordErrorRate,
    .syllableErrorRate,
  ]
}

extension EvalReport {
  /// This report (A) against `other` (B) on the fixtures both ran: for each
  /// metric, the paired bootstrap of B minus A. Each resample draws the same
  /// fixtures for both, so what the fixtures share cancels out (Koehn 2004).
  /// Only one kind of fixture when `group` is given.
  public func compare(
    to other: EvalReport, metrics: [Metric] = Metric.headline, group: String? = nil,
    bootstrap: Bootstrap = .standard
  ) throws -> Comparison {
    let shared = Set(runs.flatMap(\.results).map(\.name))
      .intersection(other.runs.flatMap(\.results).map(\.name)).sorted()
    let a = ScoreTable(self, names: shared, group: group)
    let b = ScoreTable(other, names: shared, group: group)
    let samples = bootstrap.samples(of: a.names.count)
    guard !samples.isEmpty else { throw NoSharedFixtures() }
    var differences: [Metric: [Double]] = [:]
    for sample in samples {
      let valuesA = a.values(metrics, over: sample)
      let valuesB = b.values(metrics, over: sample)
      for metric in metrics {
        if let valueA = valuesA[metric], let valueB = valuesB[metric] {
          differences[metric, default: []].append(valueB - valueA)
        }
      }
    }
    let fullA = a.values(metrics, over: a.everyFixture)
    let fullB = b.values(metrics, over: b.everyFixture)
    let comparisons = metrics.compactMap { metric -> PairedComparison? in
      guard let valueA = fullA[metric], let valueB = fullB[metric],
        let values = differences[metric], let interval = bootstrap.interval(of: values)
      else { return nil }
      return PairedComparison(
        metric: metric, a: valueA, b: valueB, interval: interval,
        standardError: Bootstrap.standardDeviation(of: values))
    }
    return Comparison(
      fixtures: a.names.count, runsA: runs.count, runsB: other.runs.count,
      bootstrap: bootstrap.resamples, comparisons: comparisons)
  }
}
