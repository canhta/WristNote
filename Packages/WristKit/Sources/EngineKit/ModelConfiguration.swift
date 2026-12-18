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
    /// Whether the model takes `prompt_cache_options` and bills a cache write
    /// at 1.25 times its input price: GPT-5.6 and later. Earlier models cache
    /// implicitly and charge no write (developers.openai.com/api/docs/guides/prompt-caching).
    public let explicitCaching: Bool

    public init(
      id: String, dollarsPerMillionInputTokens: Decimal,
      dollarsPerMillionCachedInputTokens: Decimal, dollarsPerMillionOutputTokens: Decimal,
      explicitCaching: Bool = false
    ) {
      self.id = id
      self.dollarsPerMillionInputTokens = dollarsPerMillionInputTokens
      self.dollarsPerMillionCachedInputTokens = dollarsPerMillionCachedInputTokens
      self.dollarsPerMillionOutputTokens = dollarsPerMillionOutputTokens
      self.explicitCaching = explicitCaching
    }

    /// What `tokens` cost in dollars at this model's prices: uncached input,
    /// cached input and output, each per million.
    public func cost(of tokens: TokenUsage) -> Decimal {
      let uncachedInput = Decimal(tokens.input - tokens.cachedInput)
      let perMillion =
        uncachedInput * dollarsPerMillionInputTokens
        + Decimal(tokens.cachedInput) * dollarsPerMillionCachedInputTokens
        + Decimal(tokens.output) * dollarsPerMillionOutputTokens
      return perMillion / 1_000_000
    }
  }

  /// OpenAI Engine transcription, per Segment.
  public let transcription: TranscriptionModel
  /// OpenAI Engine extraction for memo Recordings.
  public let memoExtraction: TextModel?
  /// OpenAI Engine extraction for meetings and lectures.
  public let longExtraction: TextModel?
  /// OpenAI Engine answers to the Wearer's questions about a Note: short input,
  /// short output, so the cheapest model. Provisional: not compared on golden yet (#91).
  public let answer: TextModel
  /// The `reasoning.effort` the extraction requests ask for, or `nil` to leave
  /// it at the model's default.
  public let extractionReasoningEffort: ReasoningEffort?
  /// The instructions the extraction requests send. The app keeps
  /// `Prompt.noteExtraction` until the Templates gate passes (#77); Eval may
  /// run `Prompt.noteExtractionCandidate`.
  public let extractionPrompt: Prompt
  /// The language hints sent with every transcription request as
  /// `languages[]` (ISO 639-1); empty sends none.
  public let transcriptionLanguages: [String]

  public init(
    transcription: TranscriptionModel, memoExtraction: TextModel?, longExtraction: TextModel?,
    answer: TextModel, extractionReasoningEffort: ReasoningEffort?,
    extractionPrompt: Prompt = .noteExtraction,
    transcriptionLanguages: [String] = ["en", "vi"]
  ) {
    self.transcription = transcription
    self.memoExtraction = memoExtraction
    self.longExtraction = longExtraction
    self.answer = answer
    self.extractionReasoningEffort = extractionReasoningEffort
    self.extractionPrompt = extractionPrompt
    self.transcriptionLanguages = transcriptionLanguages
  }

  public var allModelIDs: [String] {
    [transcription.id] + [memoExtraction, longExtraction, answer].compactMap { $0?.id }
  }

  /// What `usage` cost in dollars at these prices, or `nil` when it names a
  /// text model this configuration does not price.
  public func cost(of usage: Usage) -> Decimal? {
    let textModels = [memoExtraction, longExtraction, answer, Self.appleOnDevice].compactMap { $0 }
    var dollars =
      Decimal(usage.audioSeconds) / 60 * transcription.dollarsPerAudioMinute
    for (id, tokens) in usage.tokensByModel {
      guard let model = textModels.first(where: { $0.id == id }) else { return nil }
      dollars += model.cost(of: tokens)
    }
    return dollars
  }

  /// The text models Eval may extract with. The app's extraction model,
  /// `gpt-6-luna` with reasoning effort none, won the golden run of #20
  /// against `gpt-5.6-luna` on unsupported Items
  /// (Eval/Results/golden-compare-20261216T052458Z, docs/research/extraction-model-decision.md).
  /// Prices: docs/research/openai-audio-models.md.
  public static let extractionCandidates: [TextModel] = [
    TextModel(
      id: "gpt-5.4-mini",
      dollarsPerMillionInputTokens: Decimal(sign: .plus, exponent: -2, significand: 75),
      dollarsPerMillionCachedInputTokens: Decimal(sign: .plus, exponent: -3, significand: 75),
      dollarsPerMillionOutputTokens: Decimal(sign: .plus, exponent: -1, significand: 45)
    ),
    TextModel(
      id: "gpt-6-luna",
      dollarsPerMillionInputTokens: Decimal(sign: .plus, exponent: -1, significand: 1),
      dollarsPerMillionCachedInputTokens: Decimal(sign: .plus, exponent: -2, significand: 1),
      dollarsPerMillionOutputTokens: Decimal(sign: .plus, exponent: -1, significand: 5),
      explicitCaching: true
    ),
    TextModel(
      id: "gpt-5.6-luna",
      dollarsPerMillionInputTokens: Decimal(sign: .plus, exponent: -1, significand: 2),
      dollarsPerMillionCachedInputTokens: Decimal(sign: .plus, exponent: -2, significand: 2),
      dollarsPerMillionOutputTokens: Decimal(sign: .plus, exponent: -1, significand: 12),
      explicitCaching: true
    ),
  ]

  /// The text model Eval's judge runs on: it decides whether a predicted
  /// Item is the same Item as a gold one, and whether a Note answers a gold
  /// question (ADR-0009). It is `gpt-6-luna`, the app's own extraction model,
  /// because OpenCode Go serves it and not a stronger one. That is acceptable
  /// for a comparison of two systems on the same extraction model, where the
  /// judge's bias is the same on both sides; absolute scores are labelled as
  /// possibly optimistic, and a comparison across extraction models needs a
  /// judge that is none of them. A calibration gate decides whether it is good
  /// enough. Standard short-context prices (see `extractionCandidates`).
  public static let judge = extractionCandidates[1]

  /// The judge for a comparison across extraction models (ADR-0009): a model
  /// that is none of `extractionCandidates`, so neither compared model judges
  /// itself. OpenCode Go serves it; it passed the held-out calibration gate
  /// before its first comparison (#83). Price: platform.claude.com, Claude
  /// Haiku 5.5 overview, prompts up to 100,000 tokens.
  public static let independentJudge = TextModel(
    id: "claude-haiku-5-5",
    dollarsPerMillionInputTokens: Decimal(sign: .plus, exponent: -1, significand: 1),
    dollarsPerMillionCachedInputTokens: Decimal(sign: .plus, exponent: -2, significand: 1),
    dollarsPerMillionOutputTokens: Decimal(sign: .plus, exponent: -1, significand: 5)
  )

  /// Apple's on-device foundation model, which the Apple Engine extracts and
  /// answers with. It runs on the Wearer's device: no token is billed
  /// (developer.apple.com/documentation/foundationmodels, "Unlimited"
  /// on-device usage in the Private Cloud Compute article's table).
  public static let appleOnDevice = TextModel(
    id: "apple-on-device",
    dollarsPerMillionInputTokens: 0,
    dollarsPerMillionCachedInputTokens: 0,
    dollarsPerMillionOutputTokens: 0
  )

  /// Apple's on-device transcription, which the Apple Engine hears with:
  /// free, like the on-device model.
  public static let appleSpeech = TranscriptionModel(
    id: "apple-speech-on-device", dollarsPerAudioMinute: 0)

  /// The models of an Engine whose stages run where `transcription` and
  /// `writing` say (ADR-0004): Apple's on-device models for an Apple stage,
  /// this configuration's for an OpenAI one. Eval records a run under it.
  public func staged(transcription: EngineName, writing: EngineName) -> ModelConfiguration {
    let apple = writing == .apple
    return ModelConfiguration(
      transcription: transcription == .apple ? Self.appleSpeech : self.transcription,
      memoExtraction: apple ? Self.appleOnDevice : memoExtraction,
      longExtraction: apple ? Self.appleOnDevice : longExtraction,
      answer: apple ? Self.appleOnDevice : answer,
      extractionReasoningEffort: apple ? nil : extractionReasoningEffort,
      extractionPrompt: apple ? .appleNoteExtraction : extractionPrompt,
      transcriptionLanguages: transcriptionLanguages)
  }

  /// The Engine that transcribes under this configuration.
  public var transcriptionEngine: EngineName {
    transcription == Self.appleSpeech ? .apple : .openAI
  }

  /// The Engine that writes under this configuration.
  public var writingEngine: EngineName { answer == Self.appleOnDevice ? .apple : .openAI }

  /// `modelID` is not in `extractionCandidates`.
  public struct UnknownExtractionModel: Error, CustomStringConvertible {
    public let modelID: String

    public init(modelID: String) {
      self.modelID = modelID
    }

    public var description: String {
      "\(modelID) is not a configured extraction model; candidates: "
        + ModelConfiguration.extractionCandidates.map(\.id).joined(separator: ", ")
    }
  }

  /// This configuration with both extraction routes on one of the candidates,
  /// asking for `reasoningEffort` when given and otherwise keeping this
  /// configuration's own.
  public func extracting(
    with modelID: String, reasoningEffort: ReasoningEffort? = nil
  ) throws -> ModelConfiguration {
    guard let model = Self.extractionCandidates.first(where: { $0.id == modelID }) else {
      throw UnknownExtractionModel(modelID: modelID)
    }
    return ModelConfiguration(
      transcription: transcription, memoExtraction: model, longExtraction: model, answer: answer,
      extractionReasoningEffort: reasoningEffort ?? extractionReasoningEffort,
      extractionPrompt: extractionPrompt, transcriptionLanguages: transcriptionLanguages)
  }

  /// This configuration with its extraction requests sending `prompt`.
  public func extracting(with prompt: Prompt) -> ModelConfiguration {
    ModelConfiguration(
      transcription: transcription, memoExtraction: memoExtraction,
      longExtraction: longExtraction, answer: answer,
      extractionReasoningEffort: extractionReasoningEffort, extractionPrompt: prompt,
      transcriptionLanguages: transcriptionLanguages)
  }

  /// This configuration with its transcription requests hinting `languages`.
  public func transcribing(withLanguages languages: [String]) -> ModelConfiguration {
    ModelConfiguration(
      transcription: transcription, memoExtraction: memoExtraction,
      longExtraction: longExtraction, answer: answer,
      extractionReasoningEffort: extractionReasoningEffort, extractionPrompt: extractionPrompt,
      transcriptionLanguages: languages)
  }

  public static let current = ModelConfiguration(
    transcription: TranscriptionModel(
      id: "gpt-transcribe",
      dollarsPerAudioMinute: Decimal(sign: .plus, exponent: -4, significand: 45)
    ),
    memoExtraction: extractionCandidates[1],
    longExtraction: extractionCandidates[1],
    answer: extractionCandidates[0],
    extractionReasoningEffort: .off,
    extractionPrompt: .noteExtraction,
    transcriptionLanguages: ["en", "vi"]
  )
}

/// How much a text model reasons before it answers: the API's
/// `reasoning.effort`, from `none` (lowest) to `max`. The lowest is `off`
/// here so that `.none` never reads as an absent `ReasoningEffort?`.
public enum ReasoningEffort: String, CaseIterable, Codable, Sendable {
  case off = "none"
  case low, medium, high, xhigh, max
}
