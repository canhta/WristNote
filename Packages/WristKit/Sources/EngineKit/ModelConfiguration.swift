import Foundation
import NoteKit

/// The single home for every model ID and price the app and Eval use.
/// Code never names a model inline; it reads `ModelConfiguration.current`.
/// Sources: docs/research/openai-audio-models.md.
public struct ModelConfiguration: Hashable, Sendable {
  /// A transcription model billed per minute of audio.
  public struct TranscriptionModel: Hashable, Sendable {
    public let id: String
    public let dollarsPerAudioMinute: Decimal
  }

  /// A text model billed per million tokens (Standard tier, short context).
  public struct TextModel: Hashable, Sendable {
    public let id: String
    public let dollarsPerMillionInputTokens: Decimal
    public let dollarsPerMillionCachedInputTokens: Decimal
    public let dollarsPerMillionOutputTokens: Decimal
  }

  /// OpenAI Engine transcription, per Segment.
  public let transcription: TranscriptionModel
  /// OpenAI Engine extraction for memo Recordings.
  public let memoExtraction: TextModel?
  /// OpenAI Engine extraction for meetings and lectures.
  public let longExtraction: TextModel?
  /// OpenAI Engine answers to the Wearer's questions about a Note. Provisional, like
  /// `memoExtraction`: short input, short output, so the cheapest model.
  public let answer: TextModel

  public var allModelIDs: [String] {
    [transcription.id] + [memoExtraction, longExtraction, answer].compactMap { $0?.id }
  }

  /// What `usage` cost in dollars at these prices, or `nil` when it names a
  /// text model this configuration does not price.
  public func cost(of usage: Usage) -> Decimal? {
    let textModels = [memoExtraction, longExtraction, answer].compactMap { $0 }
    var dollars =
      Decimal(usage.audioSeconds) / 60 * transcription.dollarsPerAudioMinute
    for (id, tokens) in usage.tokensByModel {
      guard let model = textModels.first(where: { $0.id == id }) else { return nil }
      let uncachedInput = Decimal(tokens.input - tokens.cachedInput)
      let perToken =
        uncachedInput * model.dollarsPerMillionInputTokens
        + Decimal(tokens.cachedInput) * model.dollarsPerMillionCachedInputTokens
        + Decimal(tokens.output) * model.dollarsPerMillionOutputTokens
      dollars += perToken / 1_000_000
    }
    return dollars
  }

  /// Provisional extraction for both routes: the cheapest researched text
  /// model with structured output (400K context), until the Eval on real
  /// fixtures (#20) picks the model for each route.
  private static let provisionalExtraction = TextModel(
    id: "gpt-5.4-mini",
    dollarsPerMillionInputTokens: Decimal(sign: .plus, exponent: -2, significand: 75),
    dollarsPerMillionCachedInputTokens: Decimal(sign: .plus, exponent: -3, significand: 75),
    dollarsPerMillionOutputTokens: Decimal(sign: .plus, exponent: -1, significand: 45)
  )

  public static let current = ModelConfiguration(
    transcription: TranscriptionModel(
      id: "gpt-transcribe",
      dollarsPerAudioMinute: Decimal(sign: .plus, exponent: -4, significand: 45)
    ),
    memoExtraction: provisionalExtraction,
    longExtraction: provisionalExtraction,
    answer: provisionalExtraction
  )
}
