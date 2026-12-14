import Foundation

/// Transcription keywords: words the Engine should expect to hear.
public enum Keywords {
  /// The most keywords one transcription request carries.
  public static let limit = 50

  /// The terms as a transcription request accepts them: one line each, no
  /// angle brackets, no blanks, no duplicates (ignoring case), at most `limit`.
  public static func sanitised(_ terms: [String]) -> [String] {
    var seen = Set<String>()
    var keywords: [String] = []
    for term in terms {
      let cleaned = term.components(separatedBy: .newlines).joined(separator: " ")
        .filter { $0 != "<" && $0 != ">" }
        .trimmingCharacters(in: .whitespaces)
      guard !cleaned.isEmpty, seen.insert(cleaned.lowercased()).inserted else { continue }
      keywords.append(cleaned)
      if keywords.count == limit { break }
    }
    return keywords
  }
}
