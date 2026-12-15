import Foundation
import NoteKit

/// Turns transcript text into the tokens error rates count (ADR-0009): NFC,
/// lower case, without punctuation. A Vietnamese token is a syllable, because
/// Vietnamese writing puts a space between syllables.
public enum TranscriptTokens {
  /// The tokens of `text`; `folded` also drops diacritics and folds `đ` to
  /// `d`, so a tone error no longer counts.
  public static func tokens(_ text: String, folded: Bool) -> [String] {
    var normalized = text.precomposedStringWithCanonicalMapping.lowercased()
    if folded { normalized = normalized.folded }
    let kept = normalized.map { character -> Character in
      character.isLetter || character.isNumber || character == "'" || character == "’"
        || character == "%" ? character : " "
    }
    return String(kept).replacingOccurrences(of: "’", with: "'")
      .split(separator: " ")
      .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
      .filter { !$0.isEmpty }
  }

  /// Whether `phrase` appears in `tokens` as whole consecutive tokens.
  static func contains(_ phrase: [String], in tokens: [String]) -> Bool {
    guard !phrase.isEmpty, phrase.count <= tokens.count else { return false }
    return (0...(tokens.count - phrase.count)).contains { start in
      Array(tokens[start..<(start + phrase.count)]) == phrase
    }
  }
}

/// One step of a minimum edit-distance alignment of a hypothesis against a
/// reference.
public enum AlignmentStep: Hashable, Sendable {
  case match(reference: Int, hypothesis: Int)
  case substitution(reference: Int, hypothesis: Int)
  case deletion(reference: Int)
  case insertion(hypothesis: Int)

  /// The reference token this step covers; `nil` for an insertion.
  public var referenceIndex: Int? {
    switch self {
    case .match(let reference, _), .substitution(let reference, _), .deletion(let reference):
      reference
    case .insertion: nil
    }
  }
}

/// Levenshtein alignment over tokens, each edit costing 1.
public enum TokenAlignment {
  public static func align(reference: [String], hypothesis: [String]) -> [AlignmentStep] {
    let rows = reference.count
    let columns = hypothesis.count
    var cost = Array(repeating: Array(repeating: 0, count: columns + 1), count: rows + 1)
    for row in 0...rows { cost[row][0] = row }
    for column in 0...columns { cost[0][column] = column }
    if rows > 0 && columns > 0 {
      for row in 1...rows {
        for column in 1...columns {
          let same = reference[row - 1] == hypothesis[column - 1]
          cost[row][column] = min(
            cost[row - 1][column - 1] + (same ? 0 : 1),
            cost[row - 1][column] + 1,
            cost[row][column - 1] + 1)
        }
      }
    }
    var steps: [AlignmentStep] = []
    var row = rows
    var column = columns
    while row > 0 || column > 0 {
      if row > 0 && column > 0 {
        let same = reference[row - 1] == hypothesis[column - 1]
        if cost[row][column] == cost[row - 1][column - 1] + (same ? 0 : 1) {
          steps.append(
            same
              ? .match(reference: row - 1, hypothesis: column - 1)
              : .substitution(reference: row - 1, hypothesis: column - 1))
          row -= 1
          column -= 1
          continue
        }
      }
      if row > 0 && cost[row][column] == cost[row - 1][column] + 1 {
        steps.append(.deletion(reference: row - 1))
        row -= 1
      } else {
        steps.append(.insertion(hypothesis: column - 1))
        column -= 1
      }
    }
    return steps.reversed()
  }
}

/// Edits against a reference: the parts of an error rate.
public struct ErrorCounts: Codable, Hashable, Sendable {
  public var substitutions: Int
  public var deletions: Int
  public var insertions: Int
  public var referenceTokens: Int

  public init(substitutions: Int, deletions: Int, insertions: Int, referenceTokens: Int) {
    self.substitutions = substitutions
    self.deletions = deletions
    self.insertions = insertions
    self.referenceTokens = referenceTokens
  }

  public static let zero = ErrorCounts(
    substitutions: 0, deletions: 0, insertions: 0, referenceTokens: 0)

  /// The counts of a whole alignment.
  public init<Steps: Sequence<AlignmentStep>>(_ steps: Steps) {
    self = .zero
    for step in steps { add(step) }
  }

  mutating func add(_ step: AlignmentStep) {
    switch step {
    case .match: referenceTokens += 1
    case .substitution:
      substitutions += 1
      referenceTokens += 1
    case .deletion:
      deletions += 1
      referenceTokens += 1
    case .insertion: insertions += 1
    }
  }

  public var errors: Int { substitutions + deletions + insertions }

  /// Errors over reference tokens. With no reference tokens: 0 when nothing
  /// was inserted, else 1.
  public var rate: Double {
    referenceTokens == 0 ? (insertions == 0 ? 0 : 1) : Double(errors) / Double(referenceTokens)
  }

  public static func + (lhs: ErrorCounts, rhs: ErrorCounts) -> ErrorCounts {
    ErrorCounts(
      substitutions: lhs.substitutions + rhs.substitutions,
      deletions: lhs.deletions + rhs.deletions, insertions: lhs.insertions + rhs.insertions,
      referenceTokens: lhs.referenceTokens + rhs.referenceTokens)
  }
}
