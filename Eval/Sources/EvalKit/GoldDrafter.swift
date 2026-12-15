import EngineKit
import Foundation
import NoteKit
import PipelineKit

/// Drafts a gold Note for a real Recording, for a human to correct (#9): the
/// Recording is transcribed with the app's transcription model, then
/// `ModelConfiguration.goldDrafting`, a model none of the extraction
/// candidates, drafts the Items from the transcript. The draft is written next
/// to the audio as `gold.json`, marked `"reviewed": false` so no golden run
/// scores against it before the human has checked it, with the transcript
/// beside it as `transcript.txt`. Nothing is printed of either.
public struct GoldDrafter: Sendable {
  /// The drafting instructions, `Prompts/gold-draft.v1.txt`.
  public static let prompt = "gold-draft.v1"

  private let engine: OpenAIEngine
  private let model: ModelConfiguration.TextModel
  private let transcriptionModel: ModelConfiguration.TranscriptionModel

  public init(
    engine: OpenAIEngine,
    model: ModelConfiguration.TextModel = ModelConfiguration.goldDrafting,
    transcriptionModel: ModelConfiguration.TranscriptionModel = ModelConfiguration.current
      .transcription
  ) {
    self.engine = engine
    self.model = model
    self.transcriptionModel = transcriptionModel
  }

  /// What a draft wrote and cost.
  public struct Drafted: Hashable, Sendable {
    public let gold: URL
    public let transcript: URL
    public let items: Int
    public let audioSeconds: Double
    public let cost: Decimal
  }

  /// A gold Note is already there; drafting never overwrites one.
  public struct GoldNoteExists: Error, CustomStringConvertible {
    public let file: URL
    public var description: String {
      "\(file.path()) already exists; draft-gold never overwrites a gold Note"
    }
  }

  public func draft(audio: URL, kind: Mode, language: LanguageMix) async throws -> Drafted {
    let folder = audio.deletingLastPathComponent()
    let goldFile = folder.appending(path: "gold.json")
    let transcriptFile = folder.appending(path: "transcript.txt")
    guard !FileManager.default.fileExists(atPath: goldFile.path(percentEncoded: false)) else {
      throw GoldNoteExists(file: goldFile)
    }

    let noteID = UUID()
    let segmentFolder = FileManager.default.temporaryDirectory
      .appending(path: "draft-gold-\(noteID.uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: segmentFolder) }
    let segmented = try Segmenter().segment(audio, into: segmentFolder)
    let transcription = try await engine.transcribe(
      segmented.segments, vocabulary: [], for: noteID)

    let reply: OpenAIEngine.StructuredReply<GoldDraftSchema.Draft> = try await engine.respond(
      model: model,
      instructions: try Self.instructions(),
      input: GoldDraftSchema.userMessage(kind: kind, segments: transcription.segments),
      schemaName: "gold_note",
      schema: GoldDraftSchema.jsonSchema,
      reasoningEffort: nil,
      for: noteID
    )

    let gold = GoldNote(
      recordedAt: Self.recordedAt(audio),
      timeZone: TimeZone.current.identifier,
      mode: kind,
      language: language,
      vocabulary: reply.value.vocabulary,
      reviewed: false,
      items: reply.value.items.map {
        GoldItem(kind: $0.kind, text: $0.text, mustMention: $0.mustMention)
      }
    )
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(gold).write(to: goldFile, options: .withoutOverwriting)
    try GoldDraftSchema.transcriptText(transcription.segments)
      .write(to: transcriptFile, atomically: true, encoding: .utf8)

    return Drafted(
      gold: goldFile,
      transcript: transcriptFile,
      items: gold.items.count,
      audioSeconds: transcription.audioSeconds,
      cost: Decimal(transcription.audioSeconds) / 60 * transcriptionModel.dollarsPerAudioMinute
        + Self.dollars(reply.tokens, at: model)
    )
  }

  static func instructions() throws -> String {
    guard
      let url = Bundle.module.url(
        forResource: prompt, withExtension: "txt", subdirectory: "Prompts")
    else { throw EngineError.missingPrompt(prompt) }
    return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
  }

  /// When the audio file was made, which the human corrects if it is not
  /// when the Recording was.
  private static func recordedAt(_ audio: URL) -> Date {
    let values = try? audio.resourceValues(forKeys: [.creationDateKey])
    return values?.creationDate ?? Date()
  }

  private static func dollars(
    _ tokens: TokenUsage, at model: ModelConfiguration.TextModel
  ) -> Decimal {
    let uncached = Decimal(tokens.input - tokens.cachedInput)
    let perMillion =
      uncached * model.dollarsPerMillionInputTokens
      + Decimal(tokens.cachedInput) * model.dollarsPerMillionCachedInputTokens
      + Decimal(tokens.output) * model.dollarsPerMillionOutputTokens
    return perMillion / 1_000_000
  }
}

/// The shape the drafting model returns, as a strict JSON schema.
enum GoldDraftSchema {
  struct Draft: Decodable {
    struct Item: Decodable {
      let kind: ItemKind
      let text: String
      let mustMention: [String]
    }
    let vocabulary: [String]
    let items: [Item]
  }

  /// The kinds a gold Note lists: every kind but review questions, which are
  /// written fresh each time and so cannot be listed in advance.
  static let kinds = ItemKind.allCases.filter { $0 != .reviewQuestion }.map(\.rawValue)

  static func userMessage(kind: Mode, segments: [Segment]) -> String {
    """
    Kind of Recording: \(kind.rawValue)
    Transcript:
    \(segments.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n"))
    """
  }

  /// One line per Segment: its start as minutes and seconds, then its text.
  static func transcriptText(_ segments: [Segment]) -> String {
    segments.map { segment in
      let seconds = segment.startMilliseconds / 1000
      return "[\(seconds / 60):\(String(format: "%02d", seconds % 60))] \(segment.text)"
    }.joined(separator: "\n") + "\n"
  }

  static var jsonSchema: [String: Any] {
    let strings: [String: Any] = ["type": "array", "items": ["type": "string"]]
    let item: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": kinds],
        "text": ["type": "string"],
        "mustMention": strings,
      ],
      "required": ["kind", "text", "mustMention"],
      "additionalProperties": false,
    ]
    return [
      "type": "object",
      "properties": [
        "vocabulary": strings,
        "items": ["type": "array", "items": item],
      ],
      "required": ["vocabulary", "items"],
      "additionalProperties": false,
    ]
  }
}
