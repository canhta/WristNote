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
  case adherence = "judge-adherence.v2"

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
  /// What every verdict so far cost in dollars, at the prices of the model
  /// that gave it.
  func cost() async -> Decimal
}

/// The judge on `ModelConfiguration.judge` through the Responses API with a
/// strict schema. It shows the two Items in random order to cancel position
/// bias, and keeps each verdict so a pair is judged once a run, and with a
/// `VerdictCache` once across runs: the key is the prompt, schema, model and
/// reasoning effort with the pair itself, whatever order it was shown in.
public actor OpenAIJudge: Judge {
  public nonisolated let model: String
  private let engine: OpenAIEngine
  private let textModel: ModelConfiguration.TextModel
  private let reasoningEffort: ReasoningEffort?
  private let coin: @Sendable () -> Bool
  private let cache: VerdictCache?
  private var verdicts: [String: JudgeVerdict] = [:]
  private var adherenceVerdicts: [String: AdherenceVerdict] = [:]
  private var spent = TokenUsage(input: 0, cachedInput: 0, output: 0)

  /// `coin` decides, per pair, whether the gold Item is shown first.
  public init(
    engine: OpenAIEngine,
    model: ModelConfiguration.TextModel = ModelConfiguration.judge,
    reasoningEffort: ReasoningEffort? = nil,
    cache: VerdictCache? = nil,
    coin: @escaping @Sendable () -> Bool = { Bool.random() }
  ) {
    self.cache = cache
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
    let verdict: JudgeVerdict = try await respond(
      .item, "Item 1: \(first)\nItem 2: \(second)", pair: key)
    verdicts[key] = verdict
    return verdict
  }

  public func answers(_ question: GoldQuestion, in note: String) async throws -> JudgeVerdict {
    let key = "answer\u{1F}\(question.question)\u{1F}\(question.answer)\u{1F}\(note)"
    if let verdict = verdicts[key] { return verdict }
    let verdict: JudgeVerdict = try await respond(
      .answer,
      "Question: \(question.question)\nReference answer: \(question.answer)\n\nNote:\n\(note)",
      pair: key)
    verdicts[key] = verdict
    return verdict
  }

  public func adheres(_ check: AdherenceCheck) async throws -> AdherenceVerdict {
    if let verdict = adherenceVerdicts[check.input] { return verdict }
    let steps: AdherenceSteps = try await respond(.adherence, check.input, pair: check.input)
    let verdict = steps.verdict
    adherenceVerdicts[check.input] = verdict
    return verdict
  }

  public func cost() -> Decimal { textModel.cost(of: spent) }

  /// `input` is what the model reads; `pair` is what the verdict is a verdict
  /// on, which the cache keys on in place of the order the pair was shown in.
  private func respond<Value: Codable & Sendable>(
    _ prompt: JudgePrompt, _ input: String, pair: String
  ) async throws -> Value {
    let instructions = try prompt.text()
    let schema = prompt == .adherence ? Self.adherenceSchema : Self.schema
    let key = sha256Hex([
      instructions, Self.canonical(schema), textModel.id, reasoningEffort?.rawValue ?? "", pair,
    ])
    if let cache, let cached: Value = await cache.verdict(for: key) { return cached }
    let reply: OpenAIEngine.StructuredReply<Value> = try await engine.respond(
      model: textModel,
      instructions: instructions,
      input: input,
      schemaName: prompt == .adherence ? "adherence_verdict" : "verdict",
      schema: schema,
      reasoningEffort: reasoningEffort,
      for: UUID()
    )
    await cache?.store(reply.value, for: key)
    spent = TokenUsage(
      input: spent.input + reply.tokens.input,
      cachedInput: spent.cachedInput + reply.tokens.cachedInput,
      cacheWrite: spent.cacheWrite + reply.tokens.cacheWrite,
      output: spent.output + reply.tokens.output)
    return reply.value
  }

  private static func canonical(_ schema: [String: Any]) -> String {
    let data = try? JSONSerialization.data(withJSONObject: schema, options: .sortedKeys)
    return String(decoding: data ?? Data(), as: UTF8.self)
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

  /// The reason first, then one answer per step of `judge-adherence`, in
  /// the prompt's order; `AdherenceSteps.verdict` decides the pass.
  static var adherenceSchema: [String: Any] {
    let steps = [
      "present", "saysNotDiscussed", "transcriptCovers", "onFocus", "followsInstructions",
    ]
    var properties: [String: Any] = ["reason": ["type": "string"]]
    for step in steps { properties[step] = ["type": "boolean"] }
    return [
      "type": "object",
      "properties": properties,
      "required": ["reason"] + steps,
      "additionalProperties": false,
    ]
  }
}
