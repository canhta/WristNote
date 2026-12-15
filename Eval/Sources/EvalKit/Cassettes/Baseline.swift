import Foundation

/// The scores the cassettes gave when the scorer was last accepted: every
/// metric per fixture and in total. A test re-scores the cassettes and fails
/// when they differ, so a change to the scorer shows up as a diff of this
/// file in the same commit (ADR-0009).
public struct Baseline: Codable, Hashable, Sendable {
  public static let fileName = "baseline.json"

  /// Each fixture's metrics, keyed by fixture name then `Metric` raw value:
  /// the mean over its takes.
  public let fixtures: [String: [String: Double]]
  public let aggregate: [String: Double]

  public init(fixtures: [String: [String: Double]], aggregate: [String: Double]) {
    self.fixtures = fixtures
    self.aggregate = aggregate
  }

  public init(report: EvalReport) {
    let table = ScoreTable(report)
    var fixtures: [String: [String: Double]] = [:]
    for (index, name) in table.names.enumerated() {
      fixtures[name] = Self.rounded(table.values(Metric.allCases, over: [index]))
    }
    self.fixtures = fixtures
    aggregate = Self.rounded(table.values(Metric.allCases, over: table.everyFixture))
  }

  /// Metrics to six places, so the file does not move with float noise.
  private static func rounded(_ values: [Metric: Double]) -> [String: Double] {
    Dictionary(
      uniqueKeysWithValues: values.map { ($0.key.rawValue, ($0.value * 1e6).rounded() / 1e6) })
  }

  /// Where this baseline and `recorded` part, one line each; empty when they
  /// agree.
  public func differences(from recorded: Baseline) -> [String] {
    var lines: [String] = []
    for name in Set(fixtures.keys).union(recorded.fixtures.keys).sorted() {
      switch (fixtures[name], recorded.fixtures[name]) {
      case (let scored?, let expected?):
        lines += Self.differences(scored, expected, label: name)
      case (_?, nil): lines.append("\(name): has a cassette but no baseline")
      case (nil, _?): lines.append("\(name): in the baseline but has no cassette")
      case (nil, nil): break
      }
    }
    return lines + Self.differences(aggregate, recorded.aggregate, label: "total")
  }

  private static func differences(
    _ scored: [String: Double], _ expected: [String: Double], label: String
  ) -> [String] {
    Set(scored.keys).union(expected.keys).sorted().compactMap { metric in
      switch (scored[metric], expected[metric]) {
      case (let now?, let before?) where abs(now - before) < 1e-9: nil
      case (let now?, let before?):
        "\(label) \(metric): baseline \(before), cassettes now score \(now)"
      case (let now?, nil): "\(label) \(metric): not in the baseline, cassettes now score \(now)"
      case (nil, let before?):
        "\(label) \(metric): baseline \(before), cassettes no longer score it"
      case (nil, nil): nil
      }
    }
  }

  public static func load(_ file: URL) throws -> Baseline {
    try JSONDecoder().decode(Baseline.self, from: Data(contentsOf: file))
  }

  /// Writes the baseline to `file`, sorted and pretty so a change reads as a
  /// small diff.
  public func write(to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try (encoder.encode(self) + Data("\n".utf8)).write(to: file, options: .atomic)
  }
}
