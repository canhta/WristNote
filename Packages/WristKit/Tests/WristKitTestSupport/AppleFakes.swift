import EngineKit
import Foundation
import FoundationModels
import NoteKit

/// An on-device transcriber that hears the scripted text in each audio file
/// and remembers what it was asked.
public actor ScriptedTranscriber: AppleTranscriber {
  public struct Call: Hashable, Sendable {
    public let audio: URL
    public let language: SpokenLanguage
    public let vocabulary: [String]
  }

  private let speech: [URL: String]
  private let failure: EngineError?
  public private(set) var calls: [Call] = []

  /// - Parameter speech: what each audio file holds.
  public init(speech: [URL: String], failure: EngineError? = nil) {
    self.speech = speech
    self.failure = failure
  }

  public func transcribe(
    _ audio: URL, in language: SpokenLanguage, vocabulary: [String]
  ) async throws -> String {
    calls.append(Call(audio: audio, language: language, vocabulary: vocabulary))
    if let failure { throw failure }
    return speech[audio] ?? ""
  }
}

/// A language model that answers each request with the next scripted reply,
/// counts a token per four characters, and remembers every request. Like the
/// real model, it reports `contextSizeExceeded` when the instructions, the
/// prompt, the schema (200 tokens) and the tokens of the scripted answer
/// together pass its context size.
public actor ScriptedLanguageModel: AppleLanguageModel {
  public enum Reply: Sendable {
    /// Generated content, as JSON, and the tokens it took.
    case content(String, TokenUsage)
    case failure(any Error)
  }

  public struct Request: Hashable, Sendable {
    public let instructions: String
    public let prompt: String
  }

  private var replies: [Reply]
  private let size: Int
  public private(set) var requests: [Request] = []

  public init(_ replies: [Reply], contextSize: Int = 4_096) {
    self.replies = replies
    self.size = contextSize
  }

  public func contextSize() async throws -> Int { size }

  public func tokenCount(of text: String) async throws -> Int {
    (text.count + 3) / 4
  }

  public func tokenCount(of schema: GenerationSchema) async throws -> Int { 200 }

  public func respond(
    instructions: String, prompt: String, schema: GenerationSchema
  ) async throws -> AppleModelReply {
    requests.append(Request(instructions: instructions, prompt: prompt))
    guard !replies.isEmpty else { throw ScriptExhausted() }
    switch replies.removeFirst() {
    case .content(let json, let tokens):
      let used =
        (instructions.count + 3) / 4 + (prompt.count + 3) / 4 + 200 + tokens.output
      guard used <= size else {
        throw LanguageModelError.contextSizeExceeded(
          .init(contextSize: size, tokenCount: used, debugDescription: "scripted"))
      }
      return AppleModelReply(content: try GeneratedContent(json: json), tokens: tokens)
    case .failure(let error):
      throw error
    }
  }

  public struct ScriptExhausted: Error {}

  /// `object` as the model's generated content, with a small usage.
  public static func content(_ object: Any, input: Int = 900, output: Int = 300) -> Reply {
    .content(OpenAIReply.json(object), TokenUsage(input: input, cachedInput: 0, output: output))
  }
}
