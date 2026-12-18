import Foundation
import FoundationModels
import NoteKit

/// The language model the Apple Engine extracts and answers with. One
/// request is one fresh session: instructions, a prompt, and content
/// generated under a schema.
public protocol AppleLanguageModel: Sendable {
  /// The tokens one session holds: instructions, prompt, schema and the
  /// generated content together.
  func contextSize() async throws -> Int
  func tokenCount(of text: String) async throws -> Int
  func tokenCount(of schema: GenerationSchema) async throws -> Int
  func respond(instructions: String, prompt: String, schema: GenerationSchema) async throws
    -> AppleModelReply
}

/// What one request generated, and the tokens it took.
public struct AppleModelReply: Sendable {
  public let content: GeneratedContent
  public let tokens: TokenUsage

  public init(content: GeneratedContent, tokens: TokenUsage) {
    self.content = content
    self.tokens = tokens
  }
}

/// Apple's on-device foundation model (`SystemLanguageModel.default`).
/// Sources: developer.apple.com/documentation/foundationmodels/systemlanguagemodel
/// (`contextSize`, `tokenCount(for:)`), .../languagemodelsession
/// (`init(model:tools:instructions:)`,
/// `respond(to:schema:includeSchemaInPrompt:options:)`, `Response.usage`).
public struct OnDeviceLanguageModel: AppleLanguageModel {
  public init() {}

  private var model: SystemLanguageModel { .default }

  public func contextSize() async throws -> Int { model.contextSize }

  public func tokenCount(of text: String) async throws -> Int {
    try await model.tokenCount(for: text)
  }

  public func tokenCount(of schema: GenerationSchema) async throws -> Int {
    try await model.tokenCount(for: schema)
  }

  public func respond(
    instructions: String, prompt: String, schema: GenerationSchema
  ) async throws -> AppleModelReply {
    let session = LanguageModelSession(model: model, instructions: Instructions(instructions))
    // Greedy sampling: the same transcript gives the same Note.
    let response = try await session.respond(
      to: prompt, schema: schema, includeSchemaInPrompt: true,
      options: GenerationOptions(samplingMode: .greedy))
    return AppleModelReply(
      content: response.content,
      tokens: TokenUsage(
        input: response.usage.input.totalTokenCount,
        cachedInput: response.usage.input.cachedTokenCount,
        output: response.usage.output.totalTokenCount))
  }
}
