import EngineKit
import Foundation
import NoteKit

/// What a run paid OpenAI, added up from the `usage` of every reply, and what
/// it did not pay because a kept answer stood in. Prices are
/// `ModelConfiguration`'s Standard rates, with cache reads and writes; Flex is
/// half of Standard (developers.openai.com/api/docs/guides/flex-processing).
public actor CostLedger {
  /// Flex is priced at half of Standard.
  static let flexMultiplier = Decimal(string: "0.5") ?? 0

  struct TextSpend: Hashable {
    var calls = 0
    var flexCalls = 0
    var input = 0
    var cached = 0
    var written = 0
    var output = 0
  }

  private var text: [String: TextSpend] = [:]
  private var transcriptionCalls = 0
  private var audioSeconds = 0.0
  private var flexRetries = 0
  private var reusedVerdicts = 0
  private var paidVerdicts = 0
  private var reusedTranscriptions = 0

  public init() {}

  func recordText(model: String, tier: String?, tokens: TokenUsage) {
    var spend = text[model, default: TextSpend()]
    spend.calls += 1
    spend.flexCalls += tier == "flex" ? 1 : 0
    spend.input += tokens.input
    spend.cached += tokens.cachedInput
    spend.written += tokens.cacheWrite
    spend.output += tokens.output
    text[model] = spend
  }

  func recordTranscription(seconds: Double) {
    transcriptionCalls += 1
    audioSeconds += seconds
  }

  /// A Flex request answered `429 Resource Unavailable` and was sent again.
  func recordFlexRetry() { flexRetries += 1 }
  func recordReusedVerdict() { reusedVerdicts += 1 }
  func recordPaidVerdict() { paidVerdicts += 1 }
  func recordReusedTranscription() { reusedTranscriptions += 1 }

  public func summary() -> CostSummary {
    var paid = Decimal(0)
    var standard = Decimal(0)
    var unpriced: [String] = []
    var models: [CostSummary.ModelSpend] = []
    for (id, spend) in text.sorted(by: { $0.key < $1.key }) {
      models.append(
        CostSummary.ModelSpend(
          model: id, calls: spend.calls, flexCalls: spend.flexCalls, inputTokens: spend.input,
          cachedTokens: spend.cached, cacheWriteTokens: spend.written,
          outputTokens: spend.output))
      guard let model = ModelConfiguration.priced(id) else {
        unpriced.append(id)
        continue
      }
      let atStandard = model.cost(
        of: TokenUsage(
          input: spend.input, cachedInput: spend.cached, cacheWrite: spend.written,
          output: spend.output))
      let flexShare = Decimal(spend.flexCalls) / Decimal(spend.calls)
      standard += atStandard
      paid += atStandard * (1 - flexShare * (1 - Self.flexMultiplier))
    }
    let audio =
      Decimal(audioSeconds) / 60 * ModelConfiguration.current.transcription.dollarsPerAudioMinute
    return CostSummary(
      paid: paid + audio, standard: standard + audio, models: models,
      unpricedModels: unpriced, transcriptionCalls: transcriptionCalls,
      audioSeconds: audioSeconds, flexRetries: flexRetries, reusedVerdicts: reusedVerdicts,
      paidVerdicts: paidVerdicts, reusedTranscriptions: reusedTranscriptions)
  }
}

extension ModelConfiguration {
  /// The priced text model with `id`, among the app's and Eval's models.
  static func priced(_ id: String) -> TextModel? {
    (extractionCandidates + [judge, current.answer]).first { $0.id == id }
  }
}

/// A run's OpenAI spend: `paid` is what OpenAI billed (Flex rate, cache reads
/// and writes), `standard` what the same calls and tokens cost at Standard
/// rates.
public struct CostSummary: Codable, Hashable, Sendable {
  public struct ModelSpend: Codable, Hashable, Sendable {
    public let model: String
    public let calls: Int
    public let flexCalls: Int
    public let inputTokens: Int
    public let cachedTokens: Int
    public let cacheWriteTokens: Int
    public let outputTokens: Int
  }

  public let paid: Decimal
  public let standard: Decimal
  public let models: [ModelSpend]
  /// Models the summary has no price for: their tokens are in `models`, not in
  /// the dollars.
  public let unpricedModels: [String]
  public let transcriptionCalls: Int
  public let audioSeconds: Double
  /// Flex requests sent again after `429 Resource Unavailable`.
  public let flexRetries: Int
  /// Verdicts served from the cache instead of paid, and verdicts paid.
  public let reusedVerdicts: Int
  public let paidVerdicts: Int
  /// Transcriptions served from the run's memory instead of paid.
  public let reusedTranscriptions: Int

  public var inputTokens: Int { models.map(\.inputTokens).reduce(0, +) }
  public var cachedTokens: Int { models.map(\.cachedTokens).reduce(0, +) }
  public var textCalls: Int { models.map(\.calls).reduce(0, +) }
  public var flexCalls: Int { models.map(\.flexCalls).reduce(0, +) }

  /// The share of input tokens read from the prompt cache.
  public var cachedShare: Double {
    inputTokens == 0 ? 0 : Double(cachedTokens) / Double(inputTokens)
  }

  /// The share of the judge's verdicts that came from the cache.
  public var verdictHitRate: Double {
    let all = reusedVerdicts + paidVerdicts
    return all == 0 ? 0 : Double(reusedVerdicts) / Double(all)
  }

  /// The report lines: the cost first, then what produced it.
  public func lines() -> [String] {
    var lines = [
      "OpenAI cost         paid \(EvalCommand.dollars(paid)), Standard \(EvalCommand.dollars(standard)) for the same calls and tokens",
      "OpenAI calls        \(textCalls) text (\(flexCalls) on Flex, \(flexRetries) Flex retries after 429), \(transcriptionCalls) transcriptions (\(String(format: "%.1f", audioSeconds / 60)) min)",
      "Prompt cache        \(String(format: "%.1f", cachedShare * 100))% of \(inputTokens) input tokens read from the cache",
      "Judge verdicts      \(reusedVerdicts) of \(reusedVerdicts + paidVerdicts) from the cache (\(String(format: "%.1f", verdictHitRate * 100))% hit rate)",
      "Transcriptions      \(reusedTranscriptions) reused from this run's memory, \(transcriptionCalls) paid",
    ]
    for model in models {
      lines.append(
        "  \(model.model): \(model.calls) calls, in \(model.inputTokens) (cached \(model.cachedTokens), written \(model.cacheWriteTokens)), out \(model.outputTokens)"
      )
    }
    if !unpricedModels.isEmpty {
      lines.append(
        "  not priced, left out of the dollars: \(unpricedModels.joined(separator: ", "))")
    }
    return lines
  }
}
