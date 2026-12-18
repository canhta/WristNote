import Foundation
import NoteKit

extension RunRecord {
  /// The metrics of the headline table.
  static let headlineMetrics: [Metric] = [
    .criticalErrorsPerHour, .itemF1, .commitmentRecall, .unsupportedItemRate, .wordErrorRate,
    .syllableErrorRate, .foldedSyllableErrorRate,
  ]

  /// The columns of a breakdown table.
  static let breakdownMetrics: [Metric] = [
    .criticalErrorsPerHour, .itemF1, .commitmentRecall, .unsupportedItemRate, .wordErrorRate,
    .syllableErrorRate,
  ]

  /// The report a person reads: the same numbers as the JSON record. A golden
  /// report holds aggregates only (ADR-0008): no fixture, no breakdown finer
  /// than the kind.
  public var markdown: String {
    var out: [String] = ["# Eval report: \(set)", ""]
    out += summary
    out += headline
    out += stagesSection
    out += breakdowns
    out += operationsSection
    out += spendSection
    if let detail { out += worstSection(detail) }
    out += judgeSection
    return out.joined(separator: "\n") + "\n"
  }

  private var summary: [String] {
    let configuration = [
      "transcription \(description.transcriptionModel)",
      "memo extraction \(description.memoExtractionModel ?? "none")",
      "long extraction \(description.longExtractionModel ?? "none")",
      "reasoning effort \(description.extractionReasoningEffort ?? "default")",
      "keywords \(description.keywords ? "on" : "off")",
      "languages \(description.languages.isEmpty ? "none" : description.languages.joined(separator: "+"))",
    ].joined(separator: ", ")
    var notes: [String] = []
    if description.inference != Inference.openai.rawValue {
      notes.append(
        "- Inference: \(description.inference) (a plan allowance, not dollars: every cost below is a list-price estimate)"
      )
    }
    switch description.transcription {
    case .live: break
    case .replay:
      notes.append(
        "- Note: transcription replayed from the cassettes, not re-measured: WER, SyER and entity recall repeat the recording run, the audio cost is the recorded one, and latency is extraction only"
      )
    case .reference:
      notes.append(
        "- Note: transcription not measured: the Engine extracted from each fixture's reference transcript, written by people, and heard no audio. WER, SyER and entity recall compare that transcript with itself, the end-to-end Note is the one on the reference transcript, costs leave out transcription, and latency is extraction only. Valid for extraction, prompt and model decisions, not for transcription decisions"
      )
    }
    if let spend, spend.flexCalls > 0 {
      notes.append(
        "- Note: \(spend.flexCalls) of \(spend.textCalls) OpenAI text calls ran on Flex, which is slower than Standard: the latency below is not the app's. `--standard` sends Standard, for a run that measures latency"
      )
    }
    return [
      "\(date.formatted(.iso8601)) · \(description.engine) · \(fixtures) fixtures, \(description.runs) \(description.runs == 1 ? "run" : "runs"), \(scored) scored, \(failed) failed",
      "",
      "- Models: \(configuration)",
      "- Prompts: \(description.prompts.joined(separator: ", "))",
    ] + notes + [""]
  }

  /// What the run paid OpenAI, with what Flex and the caches saved.
  var spendSection: [String] {
    guard let spend else { return [] }
    return ["## OpenAI spend", "", "```"] + spend.lines() + ["```", ""]
  }

  private var transcriptionLabel: String {
    switch description.transcription {
    case .live: ""
    case .replay: " (replayed)"
    case .reference: " (not measured)"
    }
  }

  func value(_ metric: Metric, _ value: Double?) -> String {
    value.map { EvalCommand.format($0, of: metric) } ?? "n/a"
  }

  var headline: [String] {
    var out = [
      "## Headline", "",
      "| Metric | Mean | 95% CI over fixtures | Run SD | Worst run |", "|---|---|---|---|---|",
    ]
    for metric in Self.headlineMetrics {
      guard let spread = aggregate[metric.rawValue], let estimate = estimates[metric.rawValue]
      else { continue }
      let interval =
        "[\(value(metric, estimate.interval.low)), \(value(metric, estimate.interval.high))]"
      out.append(
        "| \(metric.label) | \(value(metric, spread.mean)) | \(interval) | \(value(metric, estimate.runStandardDeviation)) | \(value(metric, spread.worst)) |"
      )
    }
    out += [
      "",
      "| Operations | |", "|---|---|",
      "| Cost per Recording hour | \(EvalCommand.dollars(costPerRecordingHour)) |",
      "| Latency p95 per Note | \(String(format: "%.1f", operations.latencyP95Seconds)) s |",
      "| Total cost | \(EvalCommand.dollars(cost)) |",
      "",
    ]
    let resolvable = Metric.headline.compactMap { metric in
      estimates[metric.rawValue].map {
        "\(metric.label) \(value(metric, $0.minimumDetectableDifference))"
      }
    }
    if let fixtures = estimates.values.first?.fixtures, !resolvable.isEmpty {
      out += [
        "Two systems on these \(fixtures) fixtures differ detectably only by more than: \(resolvable.joined(separator: ", ")) (95% confidence, 80% power).",
        "",
      ]
    }
    return out
  }

  private var stagesSection: [String] {
    let transcription = stages.transcription
    var out = [
      "## Stages", "", "Each stage scored on its own, pooled over every fixture and run.", "",
      "| Stage | Number | Value |", "|---|---|---|",
      "| Transcription\(transcriptionLabel) | WER (en) | \(value(.wordErrorRate, transcription.wordErrorRate)) |",
      "| | SyER (vi), tones counted | \(value(.syllableErrorRate, transcription.syllableErrorRate)) |",
      "| | SyER (vi), folded | \(value(.foldedSyllableErrorRate, transcription.foldedSyllableErrorRate)) |",
      "| | Entity recall | \(value(.entityRecall, transcription.entityRecall)) of \(transcription.entities) |",
    ]
    for (label, stage) in [
      ("Extraction on the reference transcript", stages.onReference),
      ("Extraction end to end", stages.endToEnd),
    ] {
      out += [
        "| \(label) | Item F1 | \(value(.itemF1, stage.total.f1)) |",
        "| | Owner accuracy | \(value(.ownerAccuracy, stage.ownerAccuracy)) |",
        "| | Due accuracy | \(value(.dueAccuracy, stage.dueAccuracy)) |",
        "| | Unsupported Items | \(value(.unsupportedItemRate, stage.unsupportedRate)) |",
        "| | Notes within limits | \(value(.notesPassingChecks, stage.notesPassingChecks)) |",
        "| | Errors | \(stage.criticalErrors) critical, \(stage.majorErrors) major, \(stage.minorErrors) minor |",
      ]
    }
    out.append(
      "| Transcription's share | Item F1 lost to transcription | \(value(.itemF1, stages.transcriptionGap)) |"
    )
    out.append(
      "| Note | Gold questions answered | \(value(.questionsAnswered, stages.questionsAnswered)) |")
    if stages.templateAdherence != nil {
      out.append(
        "| | Template sections present | \(value(.sectionsPresent, stages.sectionsPresent)) |")
      out.append(
        "| | Template adherence | \(value(.templateAdherence, stages.templateAdherence)) |")
    }
    if let marks = stages.marks {
      out += [
        "| Flags | Marks flagged once | \(value(.marksFlaggedOnce, marks.flaggedOnceRate)) of \(marks.marks) |",
        "| | Quiet Marks unflagged | \(value(.quietMarksUnflagged, marks.quietUnflaggedRate)) of \(marks.quietMarks) |",
        "| | Flags within window | \(value(.flagsInWindow, marks.inWindowRate)) of \(marks.flags) |",
        "| | Flags on the moment | \(value(.flagsOnTheMoment, marks.onTheMomentRate)) of \(marks.marks) |",
      ]
    }
    out += ["", "End to end, per kind of Item:", ""]
    out += ["| Kind | Precision | Recall | F1 | TP | FP | FN |", "|---|---|---|---|---|---|---|"]
    for kind in ItemKind.allCases {
      guard let rates = stages.endToEnd.kinds[kind.rawValue] else { continue }
      out.append(
        "| \(kind.rawValue) | \(value(.itemF1, rates.precision)) | \(value(.itemF1, rates.recall)) | \(value(.itemF1, rates.f1)) | \(rates.truePositives) | \(rates.falsePositives) | \(rates.falseNegatives) |"
      )
    }
    return out + [""]
  }

  /// One row of a breakdown table.
  private struct Row {
    let label: String
    let fixtures: Int
    let values: [String: Double]
  }

  private var breakdowns: [String] {
    guard let detail else { return table("By kind", "Kind", goldenKindRows) }
    return table("By kind", "Kind", Self.rows(detail.byKind, order: Mode.allCases.map(\.rawValue)))
      + table(
        "By language", "Language mix",
        Self.rows(detail.byLanguage, order: LanguageMix.allCases.map(\.rawValue)))
      + table(
        "By condition", "Condition",
        Self.rows(detail.byCondition, order: Condition.allCases.map(\.rawValue)))
  }

  private static func rows(_ cells: [String: Cell], order: [String]) -> [Row] {
    order.compactMap { name in
      cells[name].map { Row(label: name, fixtures: $0.fixtures, values: $0.values) }
    }
  }

  /// A golden run's rows: the means over runs of the kinds' scores.
  private var goldenKindRows: [Row] {
    groups.keys.sorted().map { kind in
      let counts = fixturesByKindAndLanguage.filter { $0.key.hasPrefix("\(kind)/") }
      return Row(
        label: kind, fixtures: counts.values.reduce(0, +),
        values: groups[kind]?.mapValues(\.mean) ?? [:])
    }
  }

  private func table(_ title: String, _ first: String, _ rows: [Row]) -> [String] {
    var out = [
      "## \(title)", "",
      "| \(first) | Fixtures | \(Self.breakdownMetrics.map(\.label).joined(separator: " | ")) |",
      "|---|---|\(Self.breakdownMetrics.map { _ in "---" }.joined(separator: "|"))|",
    ]
    for row in rows {
      let cells = Self.breakdownMetrics.map { value($0, row.values[$0.rawValue]) }
      out.append("| \(row.label) | \(row.fixtures) | \(cells.joined(separator: " | ")) |")
    }
    return out + [""]
  }

  private var operationsSection: [String] {
    [
      "## Operations", "",
      "- Latency per Note, from the audio: p50 \(String(format: "%.1f", operations.latencyP50Seconds)) s, p95 \(String(format: "%.1f", operations.latencyP95Seconds)) s, mean \(String(format: "%.1f", meanSecondsPerFixture)) s",
      "- Runtime: \(EvalCommand.minutes(operations.totalSeconds)) over \(operations.fixtureRuns) fixture runs",
      "- Failed runs: \(operations.failedRuns) (\(EvalCommand.percent(operations.failureRate))); schema failures (reply without the documented shape): \(EvalCommand.percent(operations.schemaFailureRate)). Retries happen inside the Engine and are not counted",
      "- Cost: \(EvalCommand.dollars(cost)) in total (reference extractions included), \(EvalCommand.dollars(meanCostPerFixture)) per fixture, \(EvalCommand.dollars(costPerRecordingHour)) per Recording hour",
      "- Judge cost: \(EvalCommand.dollars(operations.judgeCost))",
      "",
    ]
  }

  private func worstSection(_ detail: DevDetail) -> [String] {
    var out = ["## Worst fixtures", ""]
    guard !detail.worst.isEmpty else { return out + ["No fixture had an error.", ""] }
    for fixture in detail.worst {
      let rates = [
        fixture.itemF1.map { "Item F1 \(value(.itemF1, $0))" },
        fixture.wordErrorRate.map { "WER \(value(.wordErrorRate, $0))" },
        fixture.syllableErrorRate.map { "SyER \(value(.syllableErrorRate, $0))" },
      ].compactMap { $0 }.joined(separator: ", ")
      out.append(
        "### \(fixture.name) (\(fixture.kind), \(fixture.language), \(fixture.condition))")
      out.append("")
      out.append(
        "\(String(format: "%.1f", fixture.criticalErrors)) critical, \(String(format: "%.0f", fixture.weightedErrors)) weighted errors per run\(rates.isEmpty ? "" : "; " + rates)"
      )
      if let failure = fixture.failure { out.append("- FAILED: \(failure)") }
      out += fixture.differences.map { "- \($0)" }
      out.append("")
    }
    return out
  }

  var judgeSection: [String] {
    var out = ["## Judge calibration", ""]
    guard let judge else {
      return out + ["Judge off: Items matched by the keyword rule, no question check.", ""]
    }
    if [description.memoExtractionModel, description.longExtractionModel].contains(judge.model) {
      out += [
        "The judge is the extraction model: judge = extraction model; absolute values may be optimistic. Compare only systems on the same extraction model (the judge's bias is then the same on both sides), never extraction models.",
        "",
      ]
    }
    let agreement = judge.calibration
    out.append(
      "\(judge.model) on the \(judge.calibrationSet) split, \(agreement.items) pairs: accuracy \(EvalCommand.percent(agreement.accuracy)), kappa \(String(format: "%.3f", agreement.kappa)); the golden gate needs \(EvalCommand.percent(Agreement.minimumAccuracy)) and \(String(format: "%.1f", Agreement.minimumKappa)): \(agreement.passesGate ? "passed" : "FAILED"). Prompts: \(judge.prompts.joined(separator: ", "))."
    )
    out += ["", "| Group | n | Accuracy | 95% CI | Kappa | 95% CI |", "|---|---|---|---|---|---|"]
    for estimate in judge.estimates {
      let accuracy = estimate.accuracyInterval
      let kappa = estimate.kappaInterval
      out.append(
        "| \(estimate.group) | \(estimate.n) | \(EvalCommand.percent(estimate.accuracy)) | [\(EvalCommand.percent(accuracy.low)), \(EvalCommand.percent(accuracy.high))] | \(estimate.kappa.map { String(format: "%.3f", $0) } ?? "n/a") | \(kappa.map { "[\(String(format: "%.3f", $0.low)), \(String(format: "%.3f", $0.high))]" } ?? "n/a") |"
      )
    }
    return out + [""]
  }
}
