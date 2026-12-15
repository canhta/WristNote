import Foundation

/// The size of a difference a set of fixtures can resolve (Miller 2024):
/// δ = (z_{α/2} + z_β) · SE, at a two-sided 5% level and 80% power.
public enum DetectableDifference {
  public static let zAlpha = 1.959_964
  public static let zBeta = 0.841_621

  public static func minimum(standardError: Double) -> Double {
    (zAlpha + zBeta) * standardError
  }
}

extension RunSpread {
  /// The variance between runs (n − 1 in the denominator): how much the
  /// Engine's answer moves when nothing else does. 0 with fewer than 2 runs.
  public var variance: Double {
    let spread = Bootstrap.standardDeviation(of: perRun)
    return spread * spread
  }

  public var standardDeviation: Double { Bootstrap.standardDeviation(of: perRun) }
}

/// One metric with its uncertainty: the mean over runs, a 95% bootstrap
/// interval over fixtures, and the spread between runs.
public struct MetricEstimate: Codable, Hashable, Sendable {
  public let mean: Double
  /// A percentile bootstrap over fixtures, each fixture's runs kept together.
  public let interval: ConfidenceInterval
  /// The standard deviation of the resampled means.
  public let standardError: Double
  /// The standard deviation of the metric between runs; 0 with one run.
  public let runStandardDeviation: Double
  public let runs: Int
  public let fixtures: Int

  /// The smallest difference between two systems on these fixtures that a
  /// comparison would call real, taking the two as independent. A paired
  /// comparison on the same fixtures resolves less than that only when the
  /// systems' errors are unrelated.
  public var minimumDetectableDifference: Double {
    DetectableDifference.minimum(standardError: standardError * 2.0.squareRoot())
  }
}

extension EvalReport {
  /// Each metric that applies, with its 95% bootstrap interval over fixtures
  /// and its spread between runs. Only one kind of fixture (`memo`,
  /// `meeting`, `lecture`) when `group` is given.
  public func estimates(
    group: String? = nil, metrics: [Metric] = Metric.allCases, bootstrap: Bootstrap = .standard
  ) -> [Metric: MetricEstimate] {
    let table = ScoreTable(self, group: group)
    let samples = bootstrap.samples(of: table.names.count)
    guard !samples.isEmpty else { return [:] }
    var replicates: [Metric: [Double]] = [:]
    for sample in samples {
      for (metric, value) in table.values(metrics, over: sample) {
        replicates[metric, default: []].append(value)
      }
    }
    let full = table.values(metrics, over: table.everyFixture)
    var estimates: [Metric: MetricEstimate] = [:]
    for metric in metrics {
      guard let mean = full[metric], let values = replicates[metric],
        let interval = bootstrap.interval(of: values),
        let spread = spread(of: metric, group: group)
      else { continue }
      estimates[metric] = MetricEstimate(
        mean: mean, interval: interval,
        standardError: Bootstrap.standardDeviation(of: values),
        runStandardDeviation: spread.standardDeviation, runs: runs.count,
        fixtures: table.names.count)
    }
    return estimates
  }

  public func estimate(
    of metric: Metric, group: String? = nil, bootstrap: Bootstrap = .standard
  ) -> MetricEstimate? {
    estimates(group: group, metrics: [metric], bootstrap: bootstrap)[metric]
  }
}
