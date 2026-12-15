import Foundation

/// Text an Engine sends a model, kept in a versioned resource file
/// (`Prompts/<name>.v<version>.txt`) instead of inline. A change to a prompt
/// is a new version, measured with the Eval before it replaces the old one.
public struct Prompt: Hashable, Sendable {
  public let name: String
  public let version: Int

  /// The OpenAI Engine's instructions for turning a transcript into a Note.
  public static let noteExtraction = Prompt(name: "note-extraction", version: 2)
  /// The OpenAI Engine's instructions for answering a question about a Note.
  public static let answer = Prompt(name: "answer", version: 1)
  /// The context every OpenAI transcription request starts its prompt with.
  public static let transcriptionContext = Prompt(name: "transcription-context", version: 1)

  /// `name.vversion`, as the resource is named.
  public var id: String { "\(name).v\(version)" }

  /// The prompt's text, without a trailing newline.
  public func text() throws -> String {
    guard
      let url = Bundle.module.url(forResource: id, withExtension: "txt", subdirectory: "Prompts")
    else { throw EngineError.missingPrompt(id) }
    return try String(contentsOf: url, encoding: .utf8)
      .trimmingCharacters(in: .newlines)
  }
}
