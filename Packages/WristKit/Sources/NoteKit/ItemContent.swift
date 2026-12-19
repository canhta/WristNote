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

extension ItemKind {
  /// The kinds the Wearer can tick off and add to Reminders: to-dos
  /// (GLOSSARY.md).
  public static let toDoKinds: Set<ItemKind> = [.commitment, .task, .ask]
  /// The to-do kinds Add to Reminders selects when the Note's Template names
  /// none: Commitments and Tasks. Asks stay the Wearer's choice.
  public static let defaultToDoKinds: Set<ItemKind> = [.commitment, .task]

  public var isToDo: Bool { Self.toDoKinds.contains(self) }
}

/// How urgent a to-do is: set only when the speech said so, or by the Wearer.
public enum ItemPriority: String, CaseIterable, Codable, Hashable, Sendable {
  case high
  case medium
  case low

  /// What the Wearer reads for this priority.
  public func name(in locale: Locale = .current) -> String {
    switch self {
    case .high: localized("High", table: "WearerWords", in: locale)
    case .medium: localized("Medium", table: "WearerWords", in: locale)
    case .low: localized("Low", table: "WearerWords", in: locale)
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
  /// The Item as one full sentence.
  public var text: String
  /// A to-do's short imperative title ("Send Lan the revised deck"); empty
  /// for any other kind.
  public var title: String
  /// A to-do's what, for whom, why and constraints, as said; often empty.
  public var details: String
  public var wristText: String
  public var owner: Owner
  /// The day it is due, and the time of day when `dueHasTime`.
  public var due: Date?
  /// Whether a time of day was said or set, so `due` is a moment rather than
  /// a day.
  public var dueHasTime: Bool
  public var priority: ItemPriority?
  public var confidence: Double
  public var evidence: Evidence
  /// The first words of where it was said, verbatim.
  public var quote: String
  /// The Wearer ticked this to-do off.
  public var isDone: Bool

  public init(
    kind: ItemKind,
    text: String,
    title: String = "",
    details: String = "",
    wristText: String,
    owner: Owner,
    due: Date?,
    dueHasTime: Bool = false,
    priority: ItemPriority? = nil,
    confidence: Double,
    evidence: Evidence,
    quote: String = "",
    isDone: Bool = false
  ) {
    self.kind = kind
    self.text = text
    self.title = title
    self.details = details
    self.wristText = wristText
    self.owner = owner
    self.due = due
    self.dueHasTime = dueHasTime
    self.priority = priority
    self.confidence = confidence
    self.evidence = evidence
    self.quote = quote
    self.isDone = isDone
  }

  /// What a to-do is called where the Wearer acts on it: its title, or its
  /// sentence when it has none.
  public var toDoTitle: String { title.isEmpty ? text : title }
}
