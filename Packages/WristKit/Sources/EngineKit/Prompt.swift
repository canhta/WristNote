import Foundation

/// Text an Engine sends a model, kept in a versioned resource file
/// (`Prompts/<name>.v<version>.txt`) instead of inline. A change to a prompt
/// is a new version, measured with the Eval before it replaces the old one.
public struct Prompt: Hashable, Sendable {
  public let name: String
  public let version: Int

  /// The OpenAI Engine's instructions for turning a transcript into a Note,
  /// as the app sends them (`ModelConfiguration.current`).
  public static let noteExtraction = Prompt(name: "note-extraction", version: 3)
  /// The next note-extraction prompt: it writes the sections a Template asks
  /// for, under the Wearer guidance block (ADR-0012). Eval runs it; the app
  /// switches to it, and this one replaces `noteExtraction`, only when the
  /// Templates gate passes (#77).
  public static let noteExtractionCandidate = Prompt(name: "note-extraction", version: 4)
  /// Every Engine's instructions for answering a question about a Note.
  public static let answer = Prompt(name: "answer", version: 1)
  /// The Apple Engine's instructions for turning a transcript, or one window
  /// of it, into a Note: shorter than the OpenAI Engine's, to leave the
  /// on-device context for the transcript.
  public static let appleNoteExtraction = Prompt(name: "apple-note-extraction", version: 1)
  /// The Apple Engine's instructions for the title, one-liner and mode of a
  /// Note whose transcript was extracted window by window.
  public static let appleNoteMerge = Prompt(name: "apple-note-merge", version: 1)
  /// The context every OpenAI transcription request starts its prompt with.
  public static let transcriptionContext = Prompt(name: "transcription-context", version: 1)

  /// Whether this prompt honours a Template: it reads the Wearer guidance
  /// block and returns the sections the Template asks for. An earlier
  /// note-extraction prompt is sent no guidance and returns no sections.
  public var takesTemplate: Bool { name == "note-extraction" && version >= 4 }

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
