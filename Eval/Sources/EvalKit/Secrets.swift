import Foundation

/// Reads the developer key at runtime. The key is returned to the caller and
/// never printed, logged or stored.
public enum Secrets {
  public struct Missing: Error, CustomStringConvertible {
    public let file: String
    public let name: String
    public var description: String { "\(name) is not set in \(file)" }
  }

  /// `OPENAI_API_KEY` from a `KEY=VALUE` env file.
  public static func openAIKey(envFile: URL) throws -> String {
    try value(named: "OPENAI_API_KEY", envFile: envFile)
  }

  /// The value of `name` in a `KEY=VALUE` env file.
  public static func value(named variable: String, envFile: URL) throws -> String {
    let text = try String(contentsOf: envFile, encoding: .utf8)
    for line in text.split(whereSeparator: \.isNewline) {
      var entry = line.trimmingCharacters(in: .whitespaces)
      if entry.hasPrefix("export ") { entry = String(entry.dropFirst("export ".count)) }
      guard let separator = entry.firstIndex(of: "=") else { continue }
      let name = entry[..<separator].trimmingCharacters(in: .whitespaces)
      guard name == variable else { continue }
      let value = entry[entry.index(after: separator)...]
        .trimmingCharacters(in: .whitespaces)
        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
      if !value.isEmpty { return value }
    }
    throw Missing(file: envFile.path(), name: variable)
  }
}
