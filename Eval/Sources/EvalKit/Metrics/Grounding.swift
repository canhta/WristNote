import Foundation
import NaturalLanguage

/// Whether an Item is supported by the transcript it was drawn from
/// (ADR-0009): its Evidence quote is there verbatim once normalised, and
/// every name, number and date it states was said.
public enum Grounding {
  /// Whether `quote`'s tokens appear consecutively in `transcript`'s, case,
  /// punctuation and Unicode form ignored (diacritics kept).
  public static func quoteFound(_ quote: String, in transcript: String) -> Bool {
    TranscriptTokens.contains(
      TranscriptTokens.tokens(quote, folded: false),
      in: TranscriptTokens.tokens(transcript, folded: false))
  }

  /// The names, numbers and dates in `text` that `transcript` does not say,
  /// in order, as written in `text`. A name is a word the Mac tags as a name
  /// of a person, place or organisation, or a capitalised word inside a
  /// sentence; a number is a numeral or an English number word; a date is a
  /// month or weekday name. Numbers match by value, so "8" is supported by
  /// "eight" or "tám". Names and dates compare without case or diacritics.
  public static func unsupportedClaims(in text: String, transcript: String) -> [String] {
    let heard = Set(TranscriptTokens.tokens(transcript, folded: true).map(stem))
    let heardNumbers = Set(heard.compactMap(number))
    return claims(in: text).filter { claim in
      let token = stem(TranscriptTokens.tokens(claim.word, folded: true).joined(separator: " "))
      if claim.isNumber, let value = number(token) { return !heardNumbers.contains(value) }
      return !heard.contains(token)
    }.map(\.word)
  }

  /// The two-word phrases of `summary` that the Segments outside a Mark's
  /// window say and the window does not, as written folded: content taken from
  /// elsewhere in the Recording, which the name, number and date check does not
  /// see. A phrase counts only when neither of its words is in the window at
  /// all, so a phrase with a word the window uses, as any ordinary two-word
  /// phrase has, is never a leak.
  public static func phrasesFromOutside(
    in summary: String, window: String, outside: String
  ) -> [String] {
    func pairs(_ text: String) -> [[String]] {
      let tokens = TranscriptTokens.tokens(text, folded: true)
      return zip(tokens, tokens.dropFirst()).map { [$0, $1] }
    }
    let windowWords = Set(TranscriptTokens.tokens(window, folded: true))
    let windowPairs = Set(pairs(window))
    let outsidePairs = Set(pairs(outside))
    var seen = Set<[String]>()
    return pairs(summary).filter { pair in
      outsidePairs.contains(pair) && !windowPairs.contains(pair)
        && pair.allSatisfy { !windowWords.contains($0) } && seen.insert(pair).inserted
    }.map { $0.joined(separator: " ") }
  }

  struct Claim: Hashable {
    let word: String
    let isNumber: Bool
  }

  /// The claim words of `text`, as written.
  static func claims(in text: String) -> [Claim] {
    let names = taggedNames(in: text)
    var claims: [Claim] = []
    for sentence in sentences(of: text) {
      let words = sentence.split(whereSeparator: { $0.isWhitespace }).map {
        String($0).trimmingCharacters(in: .punctuationCharacters.subtracting(["%"]))
          .trimmingCharacters(in: .symbols.subtracting(["%"]))
      }.filter { !$0.isEmpty }
      for (index, word) in words.enumerated() {
        let bare = stem(word)
        let lower = bare.lowercased()
        let isNumber =
          numberWords[lower] != nil
          || (bare.contains(where: \.isNumber) && number(lower) != nil)
        // "I" and its contractions ("I'd", "I’ll") are capitalised but name nobody.
        let isPronoun = bare == "I" || bare.hasPrefix("I'") || bare.hasPrefix("I’")
        let isCapitalised = word.first?.isUppercase == true && !isPronoun
        // Month and weekday names are capitalised; lower-case "may" is a verb.
        let isDate = isCapitalised && calendarWords.contains(lower)
        if isNumber || isDate || (isCapitalised && index > 0) || names.contains(bare) {
          claims.append(Claim(word: bare, isNumber: isNumber))
        }
      }
    }
    return claims
  }

  private static func sentences(of text: String) -> [String] {
    var sentences: [String] = []
    text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
      if let sentence { sentences.append(sentence) }
    }
    return sentences
  }

  /// Words tagged as the name of a person, place or organisation that are
  /// nouns: an imperative verb opening a sentence ("Send Lan...") can be
  /// tagged as part of a name.
  private static func taggedNames(in text: String) -> Set<String> {
    let tagger = NLTagger(tagSchemes: [.nameType, .lexicalClass])
    tagger.string = text
    var names: Set<String> = []
    tagger.enumerateTags(
      in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
      options: [.omitPunctuation, .omitWhitespace]
    ) { tag, range in
      let (lexicalClass, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass)
      if let tag, [.personalName, .placeName, .organizationName].contains(tag),
        lexicalClass == .noun
      {
        names.insert(stem(String(text[range])))
      }
      return true
    }
    return names
  }

  /// The word without a possessive `'s`.
  private static func stem(_ word: String) -> String {
    for suffix in ["'s", "’s"] where word.hasSuffix(suffix) {
      return String(word.dropLast(suffix.count))
    }
    return word
  }

  /// The value a numeral or a number word names, with any `%` dropped.
  static func number(_ token: String) -> Int? {
    let digits = token.filter { $0 != "%" && $0 != "," }
    if let value = Int(digits) { return value }
    return numberWords[token] ?? vietnameseNumberWords[token]
  }

  private static let numberWords: [String: Int] = [
    "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
    "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
    "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
    "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60,
    "seventy": 70, "eighty": 80, "ninety": 90, "hundred": 100, "thousand": 1000,
  ]

  /// Vietnamese number words, folded. They only support a numeral, never
  /// make a claim: "năm" is also "year" and "ba" also "father".
  private static let vietnameseNumberWords: [String: Int] = [
    "khong": 0, "mot": 1, "hai": 2, "ba": 3, "bon": 4, "nam": 5, "sau": 6, "bay": 7,
    "tam": 8, "chin": 9, "muoi": 10,
  ]

  private static let calendarWords: Set<String> = [
    "january", "february", "march", "april", "may", "june", "july", "august", "september",
    "october", "november", "december", "monday", "tuesday", "wednesday", "thursday", "friday",
    "saturday", "sunday",
  ]
}
