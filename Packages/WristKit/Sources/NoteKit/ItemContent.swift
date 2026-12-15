import Foundation

/// What kind of line an Item is.
public enum ItemKind: String, CaseIterable, Codable, Hashable, Sendable {
  case commitment
  case ask
  case followUp
  case decision
  case keyPoint
  /// In a lecture: a term the speaker defined or stressed.
  case term
  /// In a lecture: a question to review it with.
  case reviewQuestion
  case task
  case openQuestion

  /// The plural the Wearer sees above a list of this kind of Item.
  public func heading(in locale: Locale = .current) -> String {
    switch self {
    case .commitment: localized("Commitments", table: "WearerWords", in: locale)
    case .ask: localized("Asks", table: "WearerWords", in: locale)
    case .followUp: localized("Follow-ups", table: "WearerWords", in: locale)
    case .decision: localized("Decisions", table: "WearerWords", in: locale)
    case .keyPoint: localized("Key Points", table: "WearerWords", in: locale)
    case .term: localized("Terms", table: "WearerWords", in: locale)
    case .reviewQuestion: localized("Review Questions", table: "WearerWords", in: locale)
    case .task: localized("Tasks", table: "WearerWords", in: locale)
    case .openQuestion: localized("Open Questions", table: "WearerWords", in: locale)
    }
  }
}

/// Who an Item belongs to, as inferred from the words (ADR-0003).
public enum Owner: Codable, Hashable, Sendable {
  case me
  case others
  case named(String)
  case unknown
}

/// The Segments and moment in the audio that an Item is drawn from.
public struct Evidence: Codable, Hashable, Sendable {
  public var segmentIDs: [Int]
  public var timestampMilliseconds: Int

  public init(segmentIDs: [Int], timestampMilliseconds: Int) {
    self.segmentIDs = segmentIDs
    self.timestampMilliseconds = timestampMilliseconds
  }
}

/// One Item as a value: what an Engine drafts and what a Destination receives.
public struct ItemContent: Codable, Hashable, Sendable {
  /// The longest wrist text the Watch shows.
  public static let wristTextWordLimit = 8

  public var kind: ItemKind
  public var text: String
  public var wristText: String
  public var owner: Owner
  public var due: Date?
  public var confidence: Double
  public var evidence: Evidence

  public init(
    kind: ItemKind,
    text: String,
    wristText: String,
    owner: Owner,
    due: Date?,
    confidence: Double,
    evidence: Evidence
  ) {
    self.kind = kind
    self.text = text
    self.wristText = wristText
    self.owner = owner
    self.due = due
    self.confidence = confidence
    self.evidence = evidence
  }
}
