import Foundation
import NoteKit

/// One Item as an Engine drafts it, before the pipeline checks it. Its due
/// date is what was said; the pipeline places it on the calendar.
public struct DraftItem: Codable, Hashable, Sendable {
  public var kind: ItemKind
  public var text: String
  /// A to-do's short imperative title; empty for any other kind.
  public var title: String
  /// A to-do's what, for whom, why and constraints, as said; often empty.
  public var details: String
  public var wristText: String
  public var owner: Owner
  public var due: SpokenDate?
  /// The time of day said with the due date, such as "by 3 pm".
  public var dueTime: SpokenTime?
  /// Set only when the speech said it is urgent.
  public var priority: ItemPriority?
  public var confidence: Double
  /// The cited Segments, and the moment on the Engine's timeline.
  public var evidence: Evidence
  /// The first words of where the Item was said, as the Engine copied them
  /// from the first cited Segment. Eval checks they are there (ADR-0009).
  public var quote: String

  public init(
    kind: ItemKind,
    text: String,
    title: String = "",
    details: String = "",
    wristText: String,
    owner: Owner,
    due: SpokenDate?,
    dueTime: SpokenTime? = nil,
    priority: ItemPriority? = nil,
    confidence: Double,
    evidence: Evidence,
    quote: String
  ) {
    self.kind = kind
    self.text = text
    self.title = title
    self.details = details
    self.wristText = wristText
    self.owner = owner
    self.due = due
    self.dueTime = dueTime
    self.priority = priority
    self.confidence = confidence
    self.evidence = evidence
    self.quote = quote
  }
}

/// A due date as it was said, relative to the day the Recording was made.
public enum SpokenDate: Codable, Hashable, Sendable {
  /// A calendar day, such as "March 31" (no year) or "5 January 2027".
  case date(year: Int?, month: Int, day: Int)
  /// "today" (0), "tomorrow" (1), "in two weeks" (14).
  case daysAfterRecording(Int)
  /// A weekday, 1 = Sunday to 7 = Saturday: "Friday" (`weeksAhead` 0) is the
  /// first Friday after the recording day; "Friday next week" is 1.
  case weekday(Int, weeksAhead: Int)
  /// A date was said, but which day it means is unclear ("next Friday",
  /// "end of the month", "soon").
  case ambiguous
}

/// A time of day as it was said with a due date, on a 24-hour clock.
public struct SpokenTime: Codable, Hashable, Sendable {
  public var hour: Int
  public var minute: Int

  public init(hour: Int, minute: Int) {
    self.hour = hour
    self.minute = minute
  }
}
