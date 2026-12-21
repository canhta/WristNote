import Foundation

extension String {
  /// This text in lower case without accents, so "nguyen" finds "Nguyễn" and
  /// "dat" finds "Đất". The one folding every comparison of what the Wearer
  /// typed against Note text uses. Vietnamese `đ` is a letter of its own, not
  /// `d` with a diacritic, so it is folded by hand.
  public var folded: String {
    folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .replacingOccurrences(of: "đ", with: "d")
  }
}

extension NSRegularExpression {
  /// Matches `word` (or a phrase) only where it stands whole: no letter or
  /// digit touches it on either side. Nil for an empty word.
  public static func wholeWord(_ word: String) -> NSRegularExpression? {
    guard !word.isEmpty else { return nil }
    return try? NSRegularExpression(
      pattern:
        "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: word))(?![\\p{L}\\p{N}])")
  }

  /// Whether this expression matches anywhere in `text`.
  public func matches(in text: String) -> Bool {
    firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }
}

extension String {
  /// How many times `word` stands whole in this text, matched as a
  /// correction replaces it: exactly, no letter or digit touching it.
  public func wholeWordCount(of word: String) -> Int {
    guard let expression = NSRegularExpression.wholeWord(word) else { return 0 }
    return expression.numberOfMatches(in: self, range: NSRange(startIndex..., in: self))
  }
}
