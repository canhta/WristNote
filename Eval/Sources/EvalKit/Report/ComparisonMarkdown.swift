import Foundation

extension ComparisonRecord {
  /// The report a person reads: the paired comparison first, then each
  /// system's own headline, then the judge.
  public var markdown: String {
    let comparison = self.comparison
    var out = [
      "# Eval comparison: \(a.set)", "",
      "\(date.formatted(.iso8601)) · \(a.fixtures) fixtures, \(comparison.fixtures) paired, \(comparison.runsA) runs each, paired bootstrap of \(comparison.bootstrap) resamples over fixtures",
      "",
      "- A: `\(systems[0])` (extraction \(a.description.memoExtractionModel ?? "none"), reasoning effort \(a.description.extractionReasoningEffort ?? "default"), keywords \(a.description.keywords ? "on" : "off"), languages \(a.description.languages.isEmpty ? "none" : a.description.languages.joined(separator: "+")))",
      "- B: `\(systems[1])` (extraction \(b.description.memoExtractionModel ?? "none"), reasoning effort \(b.description.extractionReasoningEffort ?? "default"), keywords \(b.description.keywords ? "on" : "off"), languages \(b.description.languages.isEmpty ? "none" : b.description.languages.joined(separator: "+")))",
      "", "## Paired comparison", "",
      "| Metric | A | B | B − A | 95% CI of B − A | Min detectable | Verdict |",
      "|---|---|---|---|---|---|---|",
    ]
    for row in comparison.comparisons {
      let metric = row.metric
      func format(_ value: Double) -> String { EvalCommand.format(value, of: metric) }
      func signed(_ value: Double) -> String { (value >= 0 ? "+" : "") + format(value) }
      let verdict =
        switch row.verdict {
        case .better(.a): "**A better**"
        case .better(.b): "**B better**"
        case .noDetectableDifference: "no detectable difference"
        case .runsLost: "no winner: runs lost"
        }
      out.append(
        "| \(metric.label) | \(format(row.a)) | \(format(row.b)) | \(signed(row.difference)) | [\(signed(row.interval.low)), \(signed(row.interval.high))] | \(format(row.minimumDetectableDifference)) | \(verdict) |"
      )
    }
    if !comparison.lostRunLines.isEmpty {
      out += ["", "**No winner is named: \(comparison.lostRunLines.joined(separator: ", ")).**"]
    }
    out += [
      "",
      "A winner is named only when the interval of B − A excludes zero and neither system lost a fixture run. Min detectable is the smallest difference these \(comparison.fixtures) fixtures resolve (95% confidence, 80% power); a difference below it needs more fixtures, not more runs.",
      "",
    ]
    for (name, record) in [("A", a), ("B", b)] {
      out += ["## System \(name) on its own", ""]
      out += record.headline.dropFirst(2)
    }
    out += a.spendSection
    out += a.judgeSection
    return out.joined(separator: "\n") + "\n"
  }
}
