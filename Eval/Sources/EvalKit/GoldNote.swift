import Foundation
import NoteKit

/// The hand-written Note a fixture Recording should produce, with the context
/// an Engine is given.
public struct GoldNote: Codable, Hashable, Sendable {
  public var recordedAt: Date
  /// An IANA time zone identifier, such as `Asia/Ho_Chi_Minh`.
  public var timeZone: String
  public var mode: Mode
  /// Names and terms passed to the Engine as its vocabulary.
  public var vocabulary: [String]
  /// The calendar event the Recording overlapped, when the fixture has one.
  public var eventTitle: String?
  public var items: [GoldItem]

  public init(
    recordedAt: Date, timeZone: String, mode: Mode, vocabulary: [String],
    eventTitle: String? = nil, items: [GoldItem]
  ) {
    self.recordedAt = recordedAt
    self.timeZone = timeZone
    self.mode = mode
    self.vocabulary = vocabulary
    self.eventTitle = eventTitle
    self.items = items
  }
}

/// One Item the gold Note contains. A predicted Item matches it when its text
/// mentions every term in `mustMention`; a term may list alternatives as
/// `a|b`. Matching ignores case and diacritics.
public struct GoldItem: Codable, Hashable, Sendable {
  public var kind: ItemKind
  public var text: String
  public var mustMention: [String]

  public init(kind: ItemKind, text: String, mustMention: [String]) {
    self.kind = kind
    self.text = text
    self.mustMention = mustMention
  }

  func isMatched(by text: String) -> Bool {
    let predicted = Self.normalized(text)
    return mustMention.allSatisfy { term in
      term.split(separator: "|").contains { predicted.contains(Self.normalized(String($0))) }
    }
  }

  static func normalized(_ text: String) -> String {
    text.folded.trimmingCharacters(in: .whitespaces)
  }
}
