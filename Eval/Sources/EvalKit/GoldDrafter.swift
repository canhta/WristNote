import EngineKit
import Foundation
import NoteKit
import PipelineKit

/// Drafts a schema 2 gold Note for a real Recording, for a human to correct
/// (#9): the Recording is transcribed with the app's transcription model,
/// then `ModelConfiguration.goldDrafting`, a model none of the extraction
/// candidates, drafts the Items, owners, due days, forbidden Items, entities
/// and QAG questions from the transcript. The draft is written next to the
/// audio as `gold.json`, with the transcript as its reference transcript
/// (one line per Segment, its language recognised on the Mac), marked
/// `"reviewed": false` so no golden run scores against it before the human
/// has checked it. Nothing of it is printed.
public struct GoldDrafter: Sendable {
  /// The drafting instructions, `Prompts/gold-draft.v2.txt`.
  public static let prompt = "gold-draft.v2"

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

  public func draft(
    audio: URL, kind: Mode, language: LanguageMix, condition: Condition = .clean
  ) async throws -> Drafted {
    let folder = audio.deletingLastPathComponent()
    let goldFile = folder.appending(path: GoldNote.fileName)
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

    let recordedAt = Self.recordedAt(audio)
    let timeZone = TimeZone.current
    let reply: OpenAIEngine.StructuredReply<GoldDraftSchema.Draft> = try await engine.respond(
      model: model,
      instructions: try Self.instructions(),
      input: GoldDraftSchema.userMessage(
        kind: kind, recordedAt: recordedAt, timeZone: timeZone,
        segments: transcription.segments),
      schemaName: "gold_note",
      schema: GoldDraftSchema.jsonSchema,
      reasoningEffort: nil,
      for: noteID
    )

    let draft = reply.value
    let gold = GoldNote(
      recordedAt: recordedAt,
      timeZone: timeZone.identifier,
      mode: kind,
      language: language,
      condition: condition,
      expectedLanguage: draft.expectedLanguage,
      vocabulary: draft.vocabulary,
      reviewed: false,
      transcript: GoldDraftSchema.referenceLines(transcription.segments),
      items: draft.items.map {
        GoldItem(
          kind: $0.kind, text: $0.text, mustMention: $0.mustMention,
          owner: $0.owner.map(GoldOwner.init(word:)), due: $0.due)
      },
      forbidden: draft.forbidden.map {
        ForbiddenItem(kind: $0.kind, text: $0.text, mustMention: $0.mustMention, reason: $0.reason)
      },
      entities: draft.entities,
      questions: draft.questions
    )
    try gold.write(into: folder)

    return Drafted(
      gold: goldFile,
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
      let owner: String?
      let due: GoldDay?
    }
    struct Forbidden: Decodable {
      let kind: ItemKind?
      let text: String
      let mustMention: [String]
      let reason: ForbiddenReason
    }
    let vocabulary: [String]
    let expectedLanguage: SpokenLanguage
    let items: [Item]
    let forbidden: [Forbidden]
    let entities: [GoldEntity]
    let questions: [GoldQuestion]
  }

  /// The kinds a gold Note lists: every kind but review questions, which are
  /// written fresh each time and so cannot be listed in advance.
  static let kinds = ItemKind.allCases.filter { $0 != .reviewQuestion }.map(\.rawValue)

  static func userMessage(
    kind: Mode, recordedAt: Date, timeZone: TimeZone, segments: [Segment]
  ) -> String {
    let day = recordedAt.formatted(
      Date.VerbatimFormatStyle(
        format:
          "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits), \(weekday: .wide)",
        locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone,
        calendar: Calendar(identifier: .gregorian)))
    return """
      Kind of Recording: \(kind.rawValue)
      Recorded on: \(day)
      Time zone: \(timeZone.identifier)
      Transcript:
      \(segments.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n"))
      """
  }

  /// One reference line per Segment with words in it, in the language the
  /// Mac recognises it as (English or Vietnamese), for the human to correct.
  static func referenceLines(_ segments: [Segment]) -> [ReferenceLine] {
    segments.compactMap { segment in
      let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { return nil }
      return ReferenceLine(language: SpokenLanguage.recognised(in: text), text: text)
    }
  }

  static var jsonSchema: [String: Any] {
    let strings: [String: Any] = ["type": "array", "items": ["type": "string"]]
    let nullableString: [String: Any] = ["type": ["string", "null"]]
    let item: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": kinds],
        "text": ["type": "string"],
        "mustMention": strings,
        "owner": nullableString,
        "due": nullableString,
      ],
      "required": ["kind", "text", "mustMention", "owner", "due"],
      "additionalProperties": false,
    ]
    let forbidden: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": ["string", "null"], "enum": (kinds as [Any]) + [NSNull()]],
        "text": ["type": "string"],
        "mustMention": strings,
        "reason": ["type": "string", "enum": ForbiddenReason.allCases.map(\.rawValue)],
      ],
      "required": ["kind", "text", "mustMention", "reason"],
      "additionalProperties": false,
    ]
    let entity: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": EntityKind.allCases.map(\.rawValue)],
        "text": ["type": "string"],
      ],
      "required": ["kind", "text"],
      "additionalProperties": false,
    ]
    let question: [String: Any] = [
      "type": "object",
      "properties": [
        "question": ["type": "string"],
        "answer": ["type": "string"],
      ],
      "required": ["question", "answer"],
      "additionalProperties": false,
    ]
    return [
      "type": "object",
      "properties": [
        "vocabulary": strings,
        "expectedLanguage": [
          "type": "string", "enum": SpokenLanguage.allCases.map(\.rawValue),
        ],
        "items": ["type": "array", "items": item],
        "forbidden": ["type": "array", "items": forbidden],
        "entities": ["type": "array", "items": entity],
        "questions": ["type": "array", "items": question],
      ],
      "required": [
        "vocabulary", "expectedLanguage", "items", "forbidden", "entities", "questions",
      ],
      "additionalProperties": false,
    ]
  }
}
