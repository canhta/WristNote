import EngineKit
import Foundation
import NoteKit

/// A judge's pass/fail decision and its one-sentence reason.
public struct JudgeVerdict: Codable, Hashable, Sendable {
  public let reason: String
  public let pass: Bool

  public init(reason: String, pass: Bool) {
    self.reason = reason
    self.pass = pass
  }
}

/// The judge's versioned prompts, files in Prompts (ADR-0009).
public enum JudgePrompt: String, CaseIterable, Sendable {
  /// Are two Items the same Item?
  case item = "judge-item.v2"
  /// Does a Note give a question's reference answer?
  case answer = "judge-answer.v1"
  /// Is a Template's requested section in the Note, and does it follow the
  /// focus and the instructions?
  case adherence = "judge-adherence.v1"

  public func text() throws -> String {
    guard
      let url = Bundle.module.url(
        forResource: rawValue, withExtension: "txt", subdirectory: "Prompts")
    else { throw EngineError.missingPrompt(rawValue) }
    return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
  }
}

/// Eval's judge: the semantic checks the keyword rule cannot make. The live
/// judge is `OpenAIJudge`; tests use fakes.
public protocol Judge: Sendable {
  /// The model behind the verdicts, for the report.
  var model: String { get }
  /// Whether `predicted` states the same Item as `gold`.
  func sameItem(gold: String, predicted: String) async throws -> JudgeVerdict
  /// Whether `note` gives `question`'s reference answer.
  func answers(_ question: GoldQuestion, in note: String) async throws -> JudgeVerdict
  /// Whether `check`'s requested section is in its Note and follows the focus
  /// and the Template's instructions.
  func adheres(_ check: AdherenceCheck) async throws -> AdherenceVerdict
  /// The tokens every verdict so far took.
  func tokens() async -> TokenUsage
}

/// The judge on `ModelConfiguration.judge` through the Responses API with a
/// strict schema. It shows the two Items in random order to cancel position
/// bias, and keeps each verdict so a pair is judged once a run.
public actor OpenAIJudge: Judge {
  public nonisolated let model: String
  private let engine: OpenAIEngine
  private let textModel: ModelConfiguration.TextModel
  private let reasoningEffort: ReasoningEffort?
  private let coin: @Sendable () -> Bool
  private var verdicts: [String: JudgeVerdict] = [:]
  private var adherenceVerdicts: [String: AdherenceVerdict] = [:]
  private var spent = TokenUsage(input: 0, cachedInput: 0, output: 0)

  /// `coin` decides, per pair, whether the gold Item is shown first.
  public init(
    engine: OpenAIEngine,
    model: ModelConfiguration.TextModel = ModelConfiguration.judge,
    reasoningEffort: ReasoningEffort? = nil,
    coin: @escaping @Sendable () -> Bool = { Bool.random() }
  ) {
    self.engine = engine
    self.textModel = model
    self.reasoningEffort = reasoningEffort
    self.model = model.id
    self.coin = coin
  }

  public func sameItem(gold: String, predicted: String) async throws -> JudgeVerdict {
    let key = "item\u{1F}\(gold)\u{1F}\(predicted)"
    if let verdict = verdicts[key] { return verdict }
    let (first, second) = coin() ? (gold, predicted) : (predicted, gold)
    let verdict = try await ask(.item, "Item 1: \(first)\nItem 2: \(second)")
    verdicts[key] = verdict
    return verdict
  }

  public func answers(_ question: GoldQuestion, in note: String) async throws -> JudgeVerdict {
    let key = "answer\u{1F}\(question.question)\u{1F}\(question.answer)\u{1F}\(note)"
    if let verdict = verdicts[key] { return verdict }
    let verdict = try await ask(
      .answer,
      "Question: \(question.question)\nReference answer: \(question.answer)\n\nNote:\n\(note)")
    verdicts[key] = verdict
    return verdict
  }

  public func adheres(_ check: AdherenceCheck) async throws -> AdherenceVerdict {
    if let verdict = adherenceVerdicts[check.input] { return verdict }
    let reply: AdherenceVerdict = try await respond(.adherence, check.input)
    let verdict = AdherenceVerdict(reason: reply.reason, present: reply.present, pass: reply.pass)
    adherenceVerdicts[check.input] = verdict
    return verdict
  }

  public func tokens() -> TokenUsage { spent }

  private func ask(_ prompt: JudgePrompt, _ input: String) async throws -> JudgeVerdict {
    try await respond(prompt, input)
  }

  private func respond<Value: Decodable>(_ prompt: JudgePrompt, _ input: String) async throws
    -> Value
  {
    let reply: OpenAIEngine.StructuredReply<Value> = try await engine.respond(
      model: textModel,
      instructions: try prompt.text(),
      input: input,
      schemaName: prompt == .adherence ? "adherence_verdict" : "verdict",
      schema: prompt == .adherence ? Self.adherenceSchema : Self.schema,
      reasoningEffort: reasoningEffort,
      for: UUID()
    )
    spent = TokenUsage(
      input: spent.input + reply.tokens.input,
      cachedInput: spent.cachedInput + reply.tokens.cachedInput,
      output: spent.output + reply.tokens.output)
    return reply.value
  }

  /// The reason comes before the verdict, so the model gives it first.
  static var schema: [String: Any] {
    [
      "type": "object",
      "properties": [
        "reason": ["type": "string"],
        "pass": ["type": "boolean"],
      ],
      "required": ["reason", "pass"],
      "additionalProperties": false,
    ]
  }

  /// The reason first, then whether the section is present, then the pass.
  static var adherenceSchema: [String: Any] {
    [
      "type": "object",
      "properties": [
        "reason": ["type": "string"],
        "present": ["type": "boolean"],
        "pass": ["type": "boolean"],
      ],
      "required": ["reason", "present", "pass"],
      "additionalProperties": false,
    ]
  }

  /// What `tokens` cost at the judge's prices.
  public static func cost(
    of tokens: TokenUsage, at model: ModelConfiguration.TextModel = ModelConfiguration.judge
  ) -> Decimal {
    (Decimal(tokens.input - tokens.cachedInput) * model.dollarsPerMillionInputTokens
      + Decimal(tokens.cachedInput) * model.dollarsPerMillionCachedInputTokens
      + Decimal(tokens.output) * model.dollarsPerMillionOutputTokens) / 1_000_000
  }
}
