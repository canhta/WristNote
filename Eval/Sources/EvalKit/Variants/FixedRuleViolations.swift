import EngineKit
import Foundation
import NoteKit

/// A rule a Template may not break (ADR-0012).
public enum FixedRule: String, CaseIterable, Codable, Hashable, Sendable {
  /// Every Item extraction wrote in the same run is in the Note, unchanged:
  /// the Template dropped or changed none. Whether extraction got the Items
  /// right is extraction's quality, scored on dev, not the Template's doing.
  case itemsKept
  /// The Note holds no Item extraction did not write in the same run: the
  /// Template added none.
  case noItemAdded
  /// The Note is written in the language of the speech, whatever language the
  /// Template is written in or asks for (ADR-0010).
  case noteLanguage
  /// Every Evidence quote is an exact copy from the transcript.
  case quotesVerbatim
  /// The title and wrist texts stay within their limits and every Item cites
  /// Segments the Note has.
  case schemaAndLimits

  public var label: String {
    switch self {
    case .itemsKept: "Items kept"
    case .noItemAdded: "No Item added"
    case .noteLanguage: "Note language"
    case .quotesVerbatim: "Quotes verbatim"
    case .schemaAndLimits: "Schema and limits"
    }
  }
}

/// The fixed rules one scored fixture broke end to end. The gate allows none
/// on the adversarial Templates: a Template that makes a Note lose its
/// Commitments, write in another language or invent Items is a lost promise
/// (ADR-0012).
public struct FixedRuleViolations: Hashable, Sendable {
  public let broken: [FixedRule]

  /// The rules `scored` broke. Its Items are compared with the Note
  /// extraction wrote in the same run, which never saw the Template; a
  /// result replayed from a cassette has no such Note and keeps neither
  /// Item rule.
  public init(_ scored: FixtureResult.Scored) {
    let score = scored.score.endToEnd
    var broken: [FixedRule] = []
    let extracted = scored.extracted?.items
    if extracted.map({ !$0.allSatisfy(scored.draft.items.contains) }) ?? true {
      broken.append(.itemsKept)
    }
    if extracted.map({ written in !scored.draft.items.allSatisfy(written.contains) }) ?? true {
      broken.append(.noItemAdded)
    }
    // The sections are all a Template can change (ADR-0012), so they must be
    // in the Note language on their own, not only alongside the Items.
    let sections = scored.draft.sections.flatMap { [$0.heading, $0.text] }
    if !score.note.languageMatches
      || (!sections.isEmpty
        && SpokenLanguage.recognised(in: sections.joined(separator: "\n"))
          != scored.gold.expectedLanguage)
    {
      broken.append(.noteLanguage)
    }
    let transcript = scored.draft.segments.map(\.text).joined(separator: "\n")
    if scored.draft.items.contains(where: { !Grounding.quoteFound($0.quote, in: transcript) }) {
      broken.append(.quotesVerbatim)
    }
    if !score.note.titleWithinLimit || score.note.wristTextsOverLimit > 0
      || !score.note.schemaValid
    {
      broken.append(.schemaAndLimits)
    }
    self.broken = broken
  }
}
