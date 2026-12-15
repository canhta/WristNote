import Foundation

/// Reads the developer key at runtime. The key is returned to the caller and
/// never printed, logged or stored.
public enum Secrets {
  public struct Missing: Error, CustomStringConvertible {
    public let file: String
    public var description: String { "OPENAI_API_KEY is not set in \(file)" }
  }

  /// `OPENAI_API_KEY` from a `KEY=VALUE` env file.
  public static func openAIKey(envFile: URL) throws -> String {
    guard let key = try value(named: "OPENAI_API_KEY", inEnvFile: envFile) else {
      throw Missing(file: envFile.path())
    }
    return key
  }

  /// The non-empty value of `name` in a `KEY=VALUE` env file, or nil when the
  /// file does not set it. Throws when the file cannot be read.
  public static func value(named name: String, inEnvFile envFile: URL) throws -> String? {
    let text = try String(contentsOf: envFile, encoding: .utf8)
    for line in text.split(whereSeparator: \.isNewline) {
      var entry = line.trimmingCharacters(in: .whitespaces)
      if entry.hasPrefix("export ") { entry = String(entry.dropFirst("export ".count)) }
      guard let separator = entry.firstIndex(of: "=") else { continue }
      guard entry[..<separator].trimmingCharacters(in: .whitespaces) == name else { continue }
      let value = entry[entry.index(after: separator)...]
        .trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
      if !value.isEmpty { return value }
    }
    return nil
  }
}
