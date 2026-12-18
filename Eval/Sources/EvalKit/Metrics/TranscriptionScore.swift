import EngineKit
import Foundation

/// How a transcript compares with the reference transcript (ADR-0009):
/// word error rate for English, syllable error rate for Vietnamese both with
/// tones (diacritic-sensitive) and folded, and recall of key entities. Mixed
/// speech goes through one alignment; each edit counts for the language of
/// its reference line (an insertion for the line of the token before it).
public struct TranscriptionScore: Codable, Hashable, Sendable {
  /// Edits on English reference words: the WER.
  public var english: ErrorCounts
  /// Edits on Vietnamese reference syllables, tones counted: the SyER.
  public var vietnamese: ErrorCounts
  /// Edits on Vietnamese reference syllables with diacritics folded away.
  public var vietnameseFolded: ErrorCounts
  public var entities: Int
  public var entitiesFound: Int
  /// The entities (as written in the gold Note) the transcript missed.
  public var missedEntities: [String]

  public init(
    english: ErrorCounts, vietnamese: ErrorCounts, vietnameseFolded: ErrorCounts, entities: Int,
    entitiesFound: Int, missedEntities: [String]
  ) {
    self.english = english
    self.vietnamese = vietnamese
    self.vietnameseFolded = vietnameseFolded
    self.entities = entities
    self.entitiesFound = entitiesFound
    self.missedEntities = missedEntities
  }

  public init(reference: [ReferenceLine], hypothesis: String, entities: [GoldEntity]) {
    let sensitive = Self.counts(reference: reference, hypothesis: hypothesis, folded: false)
    let folded = Self.counts(reference: reference, hypothesis: hypothesis, folded: true)
    let heard = TranscriptTokens.tokens(hypothesis, folded: true)
    let missed = entities.filter { entity in
      !entity.text.split(separator: "|").contains { alternative in
        TranscriptTokens.contains(
          TranscriptTokens.tokens(String(alternative), folded: true), in: heard)
      }
    }
    self.init(
      english: sensitive[.english] ?? .zero,
      vietnamese: sensitive[.vietnamese] ?? .zero,
      vietnameseFolded: folded[.vietnamese] ?? .zero,
      entities: entities.count,
      entitiesFound: entities.count - missed.count,
      missedEntities: missed.map(\.text))
  }

  private static func counts(
    reference: [ReferenceLine], hypothesis: String, folded: Bool
  ) -> [SpokenLanguage: ErrorCounts] {
    var tokens: [String] = []
    var languages: [SpokenLanguage] = []
    for line in reference {
      let lineTokens = TranscriptTokens.tokens(line.text, folded: folded)
      tokens += lineTokens
      languages += Array(repeating: line.language, count: lineTokens.count)
    }
    let steps = TokenAlignment.align(
      reference: tokens, hypothesis: TranscriptTokens.tokens(hypothesis, folded: folded))
    var counts: [SpokenLanguage: ErrorCounts] = [:]
    var language = languages.first ?? reference.first?.language ?? .english
    for step in steps {
      if let index = step.referenceIndex { language = languages[index] }
      counts[language, default: .zero].add(step)
    }
    return counts
  }

  /// All edits, both languages, tones counted.
  public var overall: ErrorCounts { english + vietnamese }

  /// The WER, or `nil` when the reference has no English.
  public var wordErrorRate: Double? {
    english.referenceTokens == 0 ? nil : english.rate
  }

  /// The diacritic-sensitive SyER, or `nil` when the reference has no
  /// Vietnamese.
  public var syllableErrorRate: Double? {
    vietnamese.referenceTokens == 0 ? nil : vietnamese.rate
  }

  /// The SyER with diacritics folded away; its gap to `syllableErrorRate`
  /// is the tone and diacritic error.
  public var foldedSyllableErrorRate: Double? {
    vietnameseFolded.referenceTokens == 0 ? nil : vietnameseFolded.rate
  }

  /// Found over listed entities; 1 when none are listed.
  public var entityRecall: Double {
    entities == 0 ? 1 : Double(entitiesFound) / Double(entities)
  }

  /// Every fixture's edits and entities pooled.
  public static func total(_ scores: [TranscriptionScore]) -> TranscriptionScore {
    TranscriptionScore(
      english: scores.map(\.english).reduce(.zero, +),
      vietnamese: scores.map(\.vietnamese).reduce(.zero, +),
      vietnameseFolded: scores.map(\.vietnameseFolded).reduce(.zero, +),
      entities: scores.map(\.entities).reduce(0, +),
      entitiesFound: scores.map(\.entitiesFound).reduce(0, +),
      missedEntities: scores.flatMap(\.missedEntities))
  }
}
