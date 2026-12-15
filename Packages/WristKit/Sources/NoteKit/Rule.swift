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
  public var destination: DestinationID

  public static let defaultsKey = "rules"

  public init(id: UUID = UUID(), when condition: RuleCondition, sendTo destination: DestinationID) {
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

  /// Whether this Rule looks for a Series that is not among `knownSeries`.
  /// It can never match a Note, so the Wearer should be told, not left with a
  /// Rule that does nothing.
  public func isOrphaned(knownSeries: some Collection<UUID>) -> Bool {
    guard case .series(let seriesID) = condition else { return false }
    return !knownSeries.contains(seriesID)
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

extension Array where Element == Rule {
  /// Replaces the Rule with the edited one's `id`, keeping its place in the
  /// list. A Rule that is no longer in the list is not added back.
  public mutating func update(_ edited: Rule) {
    guard let index = firstIndex(where: { $0.id == edited.id }) else { return }
    self[index] = edited
  }
}

extension Note {
  fileprivate func contains(word: String) -> Bool {
    guard
      let expression = NSRegularExpression.wholeWord(
        word.trimmingCharacters(in: .whitespacesAndNewlines).folded)
    else { return false }
    let texts =
      [title, oneLiner] + (items ?? []).map(\.text) + segments.map(\.text)
    return texts.contains { expression.matches(in: $0.folded) }
  }
}
