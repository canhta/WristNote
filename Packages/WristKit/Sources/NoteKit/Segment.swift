/// A stretch of speech within a Recording with its transcript text: the unit
/// that is transcribed and cited as Evidence.
public struct Segment: Codable, Hashable, Sendable, Identifiable {
  public var id: Int
  public var startMilliseconds: Int
  public var durationMilliseconds: Int
  public var text: String

  public init(id: Int, startMilliseconds: Int, durationMilliseconds: Int, text: String) {
    self.id = id
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
    self.text = text
  }
}

extension [Segment] {
  /// Whether anything was said: a word that is not only a hesitation.
  /// Without one there is nothing to write a Note from, whichever Engine
  /// writes (#123).
  public var hasWords: Bool {
    contains { segment in
      segment.text.lowercased().precomposedStringWithCanonicalMapping
        .split { !$0.isLetter && !$0.isNumber }
        .contains { !hesitations.contains(String($0)) }
    }
  }
}

/// The sounds of someone about to speak, in English and Vietnamese. Words
/// that can answer something ("ừ") are left out.
private let hesitations: Set<String> = [
  "ah", "eh", "er", "erm", "hm", "hmm", "mm", "mmm", "uh", "uhm", "um", "umm",
  "à", "ờ", "ờm", "ừm",
]
