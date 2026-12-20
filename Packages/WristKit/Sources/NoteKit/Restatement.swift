import Foundation

/// Whether one line of a Note only says again what another already says, so
/// a screen shows it once: a one-liner that repeats the title, or a summary
/// that repeats the first to-do.
public enum Restatement {
  /// True when `text` adds little to `reference`. Words are compared folded
  /// (case and accents ignored), so it holds in English and Vietnamese
  /// alike. `text` repeats `reference` when it is empty, when every word of it
  /// is in `reference`, or when it holds most (60%) of the reference's words
  /// and adds at most two new words more than the reference has.
  public static func repeats(_ text: String, _ reference: String) -> Bool {
    let words = Self.words(text)
    let referenceWords = Self.words(reference)
    guard !words.isEmpty else { return true }
    guard !referenceWords.isEmpty else { return false }
    let added = words.subtracting(referenceWords)
    if added.isEmpty { return true }
    let shared = referenceWords.intersection(words)
    let coverage = Double(shared.count) / Double(referenceWords.count)
    return coverage >= 0.6 && added.count <= referenceWords.count + 2
  }

  /// True when `text` repeats `reference` or one of its clauses, the parts
  /// between `;`, `:`, `.`, `!`, `?` and dashes: so a Template section that
  /// says again half of the one-liner is known as a repeat.
  public static func repeatsAnyClause(_ text: String, of reference: String) -> Bool {
    if repeats(text, reference) { return true }
    return reference.split(whereSeparator: { ";:.!?—–".contains($0) })
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !words($0).isEmpty }
      .contains { repeats(text, $0) }
  }

  /// The distinct folded words of a text: runs of letters and digits.
  private static func words(_ text: String) -> Set<String> {
    Set(
      text.folded.split { !($0.isLetter || $0.isNumber) }.map(String.init))
  }
}
