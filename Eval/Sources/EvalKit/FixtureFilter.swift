import Foundation
import NoteKit

/// Picks fixtures out of the dev set by their place in the taxonomy (ADR-0009):
/// `--filter kind=memo|lecture,lang=vi,cond=noise`. A key left out matches
/// everything; a bar separates alternatives of one key.
public struct FixtureFilter: Hashable, Sendable {
  var kinds: Set<Mode>?
  var languages: Set<LanguageMix>?
  var conditions: Set<Condition>?

  /// Matches every fixture.
  public static let all = FixtureFilter()

  private init() {}

  public init(_ text: String) throws {
    var seen: Set<String> = []
    for pair in text.split(separator: ",") {
      let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
      guard parts.count == 2, !parts[1].isEmpty, seen.insert(parts[0]).inserted else {
        throw Invalid(reason: "'\(pair)' is not one key=value per key")
      }
      let values = parts[1].split(separator: "|").map(String.init)
      switch parts[0] {
      case "kind": kinds = Set(try values.map { try Self.value($0, of: "kind") })
      case "lang": languages = Set(try values.map { try Self.value($0, of: "lang") })
      case "cond": conditions = Set(try values.map { try Self.value($0, of: "cond") })
      default: throw Invalid(reason: "unknown key '\(parts[0])' (use kind, lang or cond)")
      }
    }
  }

  private static func value<Value: RawRepresentable & CaseIterable>(
    _ word: String, of key: String
  ) throws -> Value where Value.RawValue == String {
    guard let value = Value(rawValue: word) else {
      let known = Value.allCases.map(\.rawValue).joined(separator: ", ")
      throw Invalid(reason: "'\(word)' is not a \(key) (\(known))")
    }
    return value
  }

  public func matches(_ gold: GoldNote) -> Bool {
    (kinds?.contains(gold.mode) ?? true)
      && (languages?.contains(gold.language) ?? true)
      && (conditions?.contains(gold.condition) ?? true)
  }

  /// `count` fixtures that cover the taxonomy as widely as the count allows:
  /// one fixture from each cell (kind, language mix, condition) in turn, then
  /// a second from each, and so on. The same fixtures every time, in name
  /// order.
  public static func sample(
    _ count: Int, of fixtures: [(name: String, gold: GoldNote)]
  ) -> [(name: String, gold: GoldNote)] {
    var cells: [[(name: String, gold: GoldNote)]] = []
    var cellIndex: [String: Int] = [:]
    for fixture in fixtures {
      let key =
        "\(fixture.gold.mode.rawValue)/\(fixture.gold.language.rawValue)/\(fixture.gold.condition.rawValue)"
      if let index = cellIndex[key] {
        cells[index].append(fixture)
      } else {
        cellIndex[key] = cells.count
        cells.append([fixture])
      }
    }
    var picked: [(name: String, gold: GoldNote)] = []
    var round = 0
    while picked.count < min(count, fixtures.count) {
      for cell in cells where round < cell.count && picked.count < count {
        picked.append(cell[round])
      }
      round += 1
    }
    return picked.sorted { $0.name < $1.name }
  }

  public struct Invalid: Error, CustomStringConvertible {
    let reason: String
    public var description: String { "invalid --filter: \(reason)" }
  }
}
