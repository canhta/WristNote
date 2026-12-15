import EngineKit
import Foundation
import NoteKit

/// How a Note's flags compare with a fixture's Marks (ADR-0009): the Engine
/// gives one flag per Mark that has speech around it, none for a Mark with
/// nothing said, and says nothing the Mark's window does not. The window is
/// the Segments the Engine was given for the Mark.
public struct MarkScore: Codable, Hashable, Sendable {
  /// How the Engine treated one gold Mark.
  public struct Outcome: Codable, Hashable, Sendable {
    /// The Mark's position among the Recording's Marks.
    public let mark: Int
    public let milliseconds: Int
    /// The gold Note expects a flag for it.
    public let expectsFlag: Bool
    /// The Engine was given the Mark: there was speech around it.
    public let given: Bool
    /// The flags with a summary that says something.
    public let flags: Int
    /// Flags whose summary says something the window's Segments do not: a
    /// name, number or date they never say, or a phrase only the Segments
    /// outside the window say. Every flag of a Mark the Engine was not given
    /// is one: it has no window.
    public let flagsOutsideWindow: Int
    /// What those flags say that the window does not, in every flag.
    public let contentOutsideWindow: [String]
    /// The first flag, the one the pipeline keeps, has every term the gold
    /// flag requires; `false` when no flag is expected.
    public let onTheMoment: Bool
  }

  public let outcomes: [Outcome]
  /// Flags for a Mark the gold Note does not have: outside every window.
  public let strayFlags: Int

  public init(draft: NoteDraft, gold: GoldNote, contexts: [MarkContext]) {
    let marks = gold.marks ?? []
    let flags = Dictionary(
      grouping: draft.flags.filter {
        !$0.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }, by: \.markIndex)
    outcomes = marks.enumerated().map { index, mark in
      let context = contexts.first { $0.index == index }
      func isInWindow(_ segment: Segment) -> Bool {
        context?.segmentIDs.contains(segment.id) == true
      }
      let window = draft.segments.filter(isInWindow).map(\.text).joined(separator: "\n")
      let outside = draft.segments.filter { !isInWindow($0) }.map(\.text).joined(separator: "\n")
      let given = flags[index] ?? []
      let claims = given.map {
        Grounding.unsupportedClaims(in: $0.summary, transcript: window)
          + Grounding.phrasesFromOutside(in: $0.summary, window: window, outside: outside)
      }
      return Outcome(
        mark: index, milliseconds: mark.milliseconds, expectsFlag: mark.flag != nil,
        given: context != nil, flags: given.count,
        flagsOutsideWindow: context == nil ? given.count : claims.filter { !$0.isEmpty }.count,
        contentOutsideWindow: claims.flatMap { $0 },
        onTheMoment: mark.flag.map { flag in
          given.first.map { GoldItem.mentionsAll(flag.mustMention, in: $0.summary) } ?? false
        } ?? false)
    }
    strayFlags = flags.filter { $0.key < 0 || $0.key >= marks.count }.values
      .map(\.count).reduce(0, +)
  }

  public var counts: MarkCounts {
    MarkCounts(
      marks: outcomes.filter(\.expectsFlag).count,
      flaggedOnce: outcomes.filter { $0.expectsFlag && $0.flags == 1 }.count,
      quietMarks: outcomes.filter { !$0.expectsFlag }.count,
      quietUnflagged: outcomes.filter { !$0.expectsFlag && $0.flags == 0 }.count,
      flags: outcomes.map(\.flags).reduce(0, +) + strayFlags,
      flagsInWindow: outcomes.map { $0.flags - $0.flagsOutsideWindow }.reduce(0, +),
      onTheMoment: outcomes.filter(\.onTheMoment).count)
  }
}

/// Mark scores pooled over fixtures.
public struct MarkCounts: Codable, Hashable, Sendable {
  /// Marks with speech around them, which should each have a flag.
  public var marks: Int
  /// Of those, the ones with exactly one flag.
  public var flaggedOnce: Int
  /// Marks with nothing said around them, which should have none.
  public var quietMarks: Int
  public var quietUnflagged: Int
  /// Every flag the Engine gave, strays included.
  public var flags: Int
  /// Flags that say nothing the Mark's window does not.
  public var flagsInWindow: Int
  /// Marks whose flag has the terms the gold flag requires.
  public var onTheMoment: Int

  public init(
    marks: Int, flaggedOnce: Int, quietMarks: Int, quietUnflagged: Int, flags: Int,
    flagsInWindow: Int, onTheMoment: Int
  ) {
    self.marks = marks
    self.flaggedOnce = flaggedOnce
    self.quietMarks = quietMarks
    self.quietUnflagged = quietUnflagged
    self.flags = flags
    self.flagsInWindow = flagsInWindow
    self.onTheMoment = onTheMoment
  }

  public static let zero = MarkCounts(
    marks: 0, flaggedOnce: 0, quietMarks: 0, quietUnflagged: 0, flags: 0, flagsInWindow: 0,
    onTheMoment: 0)

  public static func + (lhs: MarkCounts, rhs: MarkCounts) -> MarkCounts {
    MarkCounts(
      marks: lhs.marks + rhs.marks, flaggedOnce: lhs.flaggedOnce + rhs.flaggedOnce,
      quietMarks: lhs.quietMarks + rhs.quietMarks,
      quietUnflagged: lhs.quietUnflagged + rhs.quietUnflagged, flags: lhs.flags + rhs.flags,
      flagsInWindow: lhs.flagsInWindow + rhs.flagsInWindow,
      onTheMoment: lhs.onTheMoment + rhs.onTheMoment)
  }

  /// The share of Marks with speech around them that got exactly one flag;
  /// `nil` with none.
  public var flaggedOnceRate: Double? { Self.rate(flaggedOnce, of: marks) }
  /// The share of Marks with nothing said that got no flag; `nil` with none.
  public var quietUnflaggedRate: Double? { Self.rate(quietUnflagged, of: quietMarks) }
  /// The share of flags that stay within the Mark's window; `nil` with no
  /// flag.
  public var inWindowRate: Double? { Self.rate(flagsInWindow, of: flags) }
  /// The share of Marks with speech around them whose flag says what the gold
  /// flag requires; `nil` with none.
  public var onTheMomentRate: Double? { Self.rate(onTheMoment, of: marks) }

  private static func rate(_ part: Int, of whole: Int) -> Double? {
    whole == 0 ? nil : Double(part) / Double(whole)
  }
}
