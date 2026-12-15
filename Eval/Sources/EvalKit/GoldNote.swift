import EngineKit
import Foundation
import NoteKit

/// How English and Vietnamese mix in a fixture Recording. A golden run's
/// record counts its fixtures by kind and by this, and by nothing more
/// specific (ADR-0008).
public enum LanguageMix: String, CaseIterable, Codable, Hashable, Sendable {
  case english = "en"
  /// English spoken with a Vietnamese accent.
  case accentedEnglish = "accent"
  /// Vietnamese and English mixed in the same Recording.
  case mixed
}

/// The hand-written Note a fixture Recording should produce, with the context
/// an Engine is given.
public struct GoldNote: Codable, Hashable, Sendable {
  public var recordedAt: Date
  /// An IANA time zone identifier, such as `Asia/Ho_Chi_Minh`.
  public var timeZone: String
  public var mode: Mode
  public var language: LanguageMix
  /// Names and terms passed to the Engine as its vocabulary.
  public var vocabulary: [String]
  /// The calendar event the Recording overlapped, when the fixture has one.
  public var eventTitle: String?
  /// A human has checked every Item against the Recording. `eval draft-gold`
  /// writes `false`; a golden run refuses a gold Note until it is `true`.
  public var reviewed: Bool
  public var items: [GoldItem]

  public init(
    recordedAt: Date, timeZone: String, mode: Mode, language: LanguageMix, vocabulary: [String],
    eventTitle: String? = nil, reviewed: Bool, items: [GoldItem]
  ) {
    self.recordedAt = recordedAt
    self.timeZone = timeZone
    self.mode = mode
    self.language = language
    self.vocabulary = vocabulary
    self.eventTitle = eventTitle
    self.reviewed = reviewed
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

  /// The kinds that say who owes what, and so decide where an Item goes.
  static let attributedKinds: Set<ItemKind> = [.commitment, .ask, .followUp]

  /// Whether a predicted Item is this gold Item's kind with an owner that fits
  /// it: a Commitment is the Wearer's, a Follow-up is someone else's, an Ask
  /// is whoever's. An unknown owner is the Engine saying it cannot tell
  /// (ADR-0003), not a wrong owner.
  func accepts(_ predicted: DraftItem) -> Bool {
    guard predicted.kind == kind else { return false }
    return switch kind {
    case .commitment: predicted.owner == .me || predicted.owner == .unknown
    case .followUp: predicted.owner != .me
    default: true
    }
  }

  static func normalized(_ text: String) -> String {
    text.folded.trimmingCharacters(in: .whitespaces)
  }
}
