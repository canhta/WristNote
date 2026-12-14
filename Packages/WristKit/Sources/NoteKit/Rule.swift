import Foundation

/// What a Rule looks for in a Note.
public enum RuleCondition: Codable, Hashable, Sendable {
  /// The Note is in this Series (by `Series.id`).
  case series(UUID)
  /// The Note has this Mode once resolved.
  case mode(Mode)
  /// The Note's title, one-liner, Items or transcript contain this word or
  /// phrase, whole, in any case.
  case word(String)
}

/// A condition the Wearer sets that sends matching Notes to a Destination,
/// which it names by identity (ADR-0004). Kept on this device in UserDefaults,
/// like the other settings.
public struct Rule: Codable, Hashable, Sendable, Identifiable {
  public var id: UUID
  public var condition: RuleCondition
  /// The raw value of the target's `DestinationID`.
  public var destination: String

  public static let defaultsKey = "rules"

  public init(id: UUID = UUID(), when condition: RuleCondition, sendTo destination: String) {
    self.id = id
    self.condition = condition
    self.destination = destination
  }

  public func matches(_ note: Note) -> Bool {
    switch condition {
    case .series(let seriesID): note.series?.id == seriesID
    case .mode(let mode): note.mode == mode
    case .word(let word): note.contains(word: word)
    }
  }

  /// The Wearer's Rules in the order they made them.
  public static func stored(in defaults: UserDefaults = .standard) -> [Rule] {
    defaults.data(forKey: defaultsKey)
      .flatMap { try? JSONDecoder().decode([Rule].self, from: $0) } ?? []
  }

  public static func store(_ rules: [Rule], in defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(rules), forKey: defaultsKey)
  }
}

extension Note {
  fileprivate func contains(word: String) -> Bool {
    let word = word.trimmingCharacters(in: .whitespacesAndNewlines).folded
    guard !word.isEmpty else { return false }
    let pattern =
      "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: word))(?![\\p{L}\\p{N}])"
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return false }
    let texts =
      [title, oneLiner] + (items ?? []).map(\.text) + segments.map(\.text)
    return texts.contains {
      let text = $0.folded
      return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
  }
}

extension String {
  fileprivate var folded: String {
    folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
  }
}
