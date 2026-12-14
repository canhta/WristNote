import Foundation

/// The hints that help transcription hear the Wearer's words: their name,
/// the people in the meeting, their vocabulary and the terms they corrected.
public enum TranscriptionKeywords {
  /// The most keywords one transcription request carries.
  public static let limit = 50

  /// The keywords for one Recording, most useful first so the cap drops the
  /// least useful: the Wearer's name, the attendees, the Wearer's vocabulary,
  /// then learned terms (newest first, as given).
  public static func make(
    wearerName: String,
    attendees: [String],
    vocabulary: [String],
    learnedTerms: [String]
  ) -> [String] {
    sanitised([wearerName] + attendees + vocabulary + learnedTerms)
  }

  /// `terms` as the transcription API accepts keywords: each on one line,
  /// without angle brackets, never blank or repeated (ignoring case), at most
  /// `limit`.
  public static func sanitised(_ terms: [String]) -> [String] {
    var seen = Set<String>()
    var keywords: [String] = []
    for term in terms {
      guard let cleaned = sanitised(term), seen.insert(cleaned.lowercased()).inserted else {
        continue
      }
      keywords.append(cleaned)
      if keywords.count == limit { break }
    }
    return keywords
  }

  /// One keyword on one line without angle brackets; nil when nothing is left.
  public static func sanitised(_ term: String) -> String? {
    let cleaned = term.filter { $0 != "<" && $0 != ">" }
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return cleaned.isEmpty ? nil : cleaned
  }
}
