import Foundation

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
  /// OpenAI Engine extraction for memo Recordings; `nil` until the Eval picks one.
  public let memoExtraction: TextModel?
  /// OpenAI Engine extraction for meetings and lectures; `nil` until the Eval picks one.
  public let longExtraction: TextModel?

  public var allModelIDs: [String] {
    [transcription.id] + [memoExtraction, longExtraction].compactMap { $0?.id }
  }

  public static let current = ModelConfiguration(
    transcription: TranscriptionModel(
      id: "gpt-transcribe",
      dollarsPerAudioMinute: Decimal(sign: .plus, exponent: -4, significand: 45)
    ),
    memoExtraction: nil,
    longExtraction: nil
  )
}
