import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// A report with every kind of fixture: two right, one that misses its
/// Commitment, one the Engine failed on.
private enum Mixed {
  static let description = RunDescription(
    engine: "Scripted", configuration: .current, keywords: true, runs: 1)
  static let date = Date(timeIntervalSince1970: 1_797_213_600)

  static func report() -> EvalReport {
    EvalReport(runs: [
      RunReport(results: [
        StatFixture.result("memo-a", right: true, elapsed: .seconds(1)),
        StatFixture.result(
          "memo-b", right: false, language: .vietnamese, condition: .noise, elapsed: .seconds(3)),
        StatFixture.result(
          "meeting-c", right: true, mode: .meeting, language: .mixed, condition: .farMic,
          elapsed: .seconds(2)),
        StatFixture.failure("meeting-d", error: "malformedResponse", elapsed: .seconds(10)),
      ])
    ])
  }

  static func record(set: FixtureSet = .dev) -> RunRecord {
    RunRecord(date: date, set: set, description: description, report: report(), judge: nil)
  }
}

@Suite struct RunRecordTests {
  @Test func theHeadlineHasEveryNumberTheWearerAndTheMaintainerReadFirst() throws {
    let record = Mixed.record()

    #expect(record.set == "dev")
    #expect(record.fixtures == 4)
    #expect(record.scored == 3)
    #expect(record.failed == 1)
    for metric in [
      Metric.criticalErrorsPerHour, .itemF1, .commitmentRecall, .unsupportedItemRate,
      .wordErrorRate,
    ] {
      #expect(record.aggregate[metric.rawValue] != nil, "\(metric)")
      #expect(record.estimates[metric.rawValue] != nil, "\(metric)")
    }
    // Two of the three scored Commitments were found, over 3 minutes of audio.
    #expect(record.aggregate[Metric.commitmentRecall.rawValue]?.mean == 2.0 / 3.0)
    #expect(record.aggregate[Metric.criticalErrorsPerHour.rawValue]?.mean == 20)
    #expect(record.costPerRecordingHour != nil)
  }

  @Test func operationsCountLatencyPercentilesAndFailures() throws {
    let operations = Mixed.record().operations

    // Latencies 1, 2, 3 and 10 seconds.
    #expect(operations.latencyP50Seconds == 2.5)
    #expect(abs(operations.latencyP95Seconds - 8.95) < 1e-9)
    #expect(operations.totalSeconds == 16)
    #expect(operations.fixtureRuns == 4)
    #expect(operations.failedRuns == 1)
    #expect(operations.failureRate == 0.25)
    #expect(operations.schemaFailureRate == 0.25)
  }

  @Test func onlyAMalformedResponseIsASchemaFailure() {
    let report = EvalReport(runs: [
      RunReport(results: [
        StatFixture.failure("meeting-a", error: "rateLimited"),
        StatFixture.failure("meeting-b", error: "malformedResponse"),
      ])
    ])
    let operations = RunRecord(
      date: Mixed.date, set: .dev, description: Mixed.description, report: report, judge: nil
    ).operations

    #expect(operations.failureRate == 1)
    #expect(operations.schemaFailureRate == 0.5)
  }

  @Test func stagesPoolEveryFixtureAndRun() throws {
    let stages = Mixed.record().stages

    #expect(stages.transcription.wordErrorRate != nil)
    #expect(stages.transcription.syllableErrorRate == nil)
    let commitments = try #require(stages.endToEnd.kinds["commitment"])
    #expect(commitments.truePositives == 2)
    #expect(commitments.falseNegatives == 1)
    #expect(stages.endToEnd.criticalErrors == 1)
    #expect(stages.onReference.total.f1 == stages.endToEnd.total.f1)
  }

  @Test func aDevRunBreaksDownByKindLanguageAndCondition() throws {
    let detail = try #require(Mixed.record().detail)

    #expect(detail.byKind["memo"]?.fixtures == 2)
    #expect(detail.byKind["meeting"]?.fixtures == 2)
    #expect(detail.byKind["meeting"]?.scored == 1)
    #expect(detail.byLanguage["vi"]?.fixtures == 1)
    #expect(detail.byCondition["noise"]?.values[Metric.commitmentRecall.rawValue] == 0)
    #expect(detail.byCondition["far-mic"]?.values[Metric.commitmentRecall.rawValue] == 1)
    #expect(detail.byCondition["clean"]?.fixtures == 2)
    #expect(detail.byLanguage["en"]?.fixtures == 2)
  }

  @Test func theWorstFixturesComeFirstWithWhatWentWrong() throws {
    let worst = try #require(Mixed.record().detail).worst

    #expect(worst.map(\.name) == ["meeting-d", "memo-b"])
    #expect(worst[0].failure == "malformedResponse")
    #expect(worst[1].failure == nil)
    #expect(worst[1].criticalErrors == 1)
    #expect(worst[1].condition == "noise")
    #expect(worst[1].differences.contains("MISSED commitment: Send Lan the deck."))
  }

  @Test func everyDevFixtureHasALine() throws {
    let lines = try #require(Mixed.record().detail).fixtureLines

    #expect(lines.map(\.name) == ["meeting-c", "meeting-d", "memo-a", "memo-b"])
    #expect(lines.first { $0.name == "memo-b" }?.criticalErrors == 1)
    #expect(lines.first { $0.name == "meeting-d" }?.failedRuns == 1)
  }

  @Test func aGoldenRecordHoldsAggregatesAndNoFixtureDetail() throws {
    let record = Mixed.record(set: .golden)

    #expect(record.set == "golden")
    #expect(record.detail == nil)
    #expect(record.groups["memo"] != nil)
    #expect(record.fixturesByKindAndLanguage["memo/vi"] == 1)
    let json = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
    for name in ["memo-a", "memo-b", "meeting-c", "meeting-d", "Send Lan the deck"] {
      #expect(!json.contains(name), "golden JSON leaked \(name)")
    }
  }

  @Test func theMarkdownReportHasEverySection() {
    let text = Mixed.record().markdown

    for heading in [
      "# Eval report: dev", "## Headline", "## Stages", "## By kind", "## By language",
      "## By condition", "## Operations", "## Worst fixtures", "meeting-d", "memo-b",
      "MISSED commitment: Send Lan the deck.",
    ] {
      #expect(text.contains(heading), "missing \(heading)")
    }
    for label in [
      "Critical errors/h", "Item F1", "Commitment recall", "Unsupported Items", "WER (en)",
    ] {
      #expect(text.contains(label), "missing \(label)")
    }
    #expect(text.contains("p95"))
    #expect(text.contains("Judge calibration"))
  }

  @Test func theReportPrintsWhatTheRunPaidOpenAIAndSaysFlexLatencyIsNotTheApps() async {
    let ledger = CostLedger()
    await ledger.recordText(
      model: "gpt-6-luna", tier: "flex",
      tokens: TokenUsage(input: 1000, cachedInput: 0, cacheWrite: 0, output: 100))
    let record = RunRecord(
      date: Mixed.date, set: .dev, description: Mixed.description, report: Mixed.report(),
      judge: nil, spend: await ledger.summary())

    let text = record.markdown

    #expect(text.contains("## OpenAI spend"))
    #expect(text.contains("OpenAI cost"))
    #expect(text.contains("1 of 1 OpenAI text calls ran on Flex"))
    #expect(!Mixed.record().markdown.contains("## OpenAI spend"))
  }

  @Test func theGoldenMarkdownIsAggregateOnly() {
    let text = Mixed.record(set: .golden).markdown

    #expect(text.contains("# Eval report: golden"))
    #expect(text.contains("## By kind"))
    for hidden in ["## By language", "## By condition", "## Worst fixtures", "memo-a", "meeting-d"]
    {
      #expect(!text.contains(hidden), "golden report leaked \(hidden)")
    }
  }
}
