import EngineKit
import Foundation

/// What a run paid OpenAI, added up from the `usage` of every reply, and what
/// it did not pay because a Flex or cache answer stood in. Prices are
/// `ModelConfiguration`'s Standard rates; the tier and cache rules are
/// developers.openai.com/api/docs/guides/flex-processing and
/// .../guides/prompt-caching.
public actor CostLedger {
  /// Flex is priced at half of Standard.
  static let flexMultiplier = Decimal(string: "0.5") ?? 0
  /// A cache write on GPT-5.6 and later is billed at 1.25 times input.
  static let cacheWriteMultiplier = Decimal(string: "1.25") ?? 0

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
  private var reusedTranscriptions = 0

  public init() {}

  func recordText(model: String, tier: String?, input: Int, cached: Int, written: Int, output: Int)
  {
    var spend = text[model, default: TextSpend()]
    spend.calls += 1
    spend.flexCalls += tier == "flex" ? 1 : 0
    spend.input += input
    spend.cached += cached
    spend.written += written
    spend.output += output
    text[model] = spend
  }

  func recordTranscription(seconds: Double) {
    transcriptionCalls += 1
    audioSeconds += seconds
  }

  /// A Flex request answered `429 Resource Unavailable` and was sent again.
  func recordFlexRetry() { flexRetries += 1 }
  func recordReusedVerdict() { reusedVerdicts += 1 }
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
      let input = model.dollarsPerMillionInputTokens
      let ordinary = Decimal(spend.input - spend.cached - spend.written)
      let tokens =
        ordinary * input + Decimal(spend.cached) * model.dollarsPerMillionCachedInputTokens
        + Decimal(spend.written) * input * Self.cacheWriteMultiplier
        + Decimal(spend.output) * model.dollarsPerMillionOutputTokens
      let flexShare = Decimal(spend.flexCalls) / Decimal(spend.calls)
      let tier = 1 - flexShare * (1 - Self.flexMultiplier)
      paid += tokens * tier / 1_000_000
      standard +=
        (Decimal(spend.input) * input + Decimal(spend.output) * model.dollarsPerMillionOutputTokens)
        / 1_000_000
    }
    let audio =
      Decimal(audioSeconds) / 60 * ModelConfiguration.current.transcription.dollarsPerAudioMinute
    return CostSummary(
      paid: paid + audio, standard: standard + audio, models: models,
      unpricedModels: unpriced, transcriptionCalls: transcriptionCalls,
      audioSeconds: audioSeconds, flexRetries: flexRetries, reusedVerdicts: reusedVerdicts,
      reusedTranscriptions: reusedTranscriptions)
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
/// rates with no cache.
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
  /// Verdicts and transcripts served from the disk cache instead of paid.
  public let reusedVerdicts: Int
  public let reusedTranscriptions: Int

  public var inputTokens: Int { models.map(\.inputTokens).reduce(0, +) }
  public var cachedTokens: Int { models.map(\.cachedTokens).reduce(0, +) }
  public var textCalls: Int { models.map(\.calls).reduce(0, +) }
  public var flexCalls: Int { models.map(\.flexCalls).reduce(0, +) }

  /// The share of input tokens read from the prompt cache.
  public var cachedShare: Double {
    inputTokens == 0 ? 0 : Double(cachedTokens) / Double(inputTokens)
  }

  /// The report lines: the cost first, then what produced it.
  public func lines() -> [String] {
    var lines = [
      "OpenAI cost         paid \(EvalCommand.dollars(paid)), Standard \(EvalCommand.dollars(standard)) for the same calls with no Flex and no cache"
    ]
    lines.append(
      "OpenAI calls        \(textCalls) text (\(flexCalls) on Flex), \(transcriptionCalls) transcriptions (\(String(format: "%.1f", audioSeconds / 60)) min), \(flexRetries) Flex retries after 429"
    )
    lines.append(
      "Prompt cache        \(String(format: "%.1f", cachedShare * 100))% of \(inputTokens) input tokens read from the cache"
    )
    lines.append(
      "Reused from disk    \(reusedVerdicts) judge verdicts, \(reusedTranscriptions) transcriptions (not paid)"
    )
    for model in models {
      lines.append(
        "  \(model.model): \(model.calls) calls, in \(model.inputTokens) (cached \(model.cachedTokens), written \(model.cacheWriteTokens)), out \(model.outputTokens)"
      )
    }
    if !unpricedModels.isEmpty {
      lines.append("  not priced, left out of the dollars: \(unpricedModels.joined(separator: ", "))")
    }
    return lines
  }
}
