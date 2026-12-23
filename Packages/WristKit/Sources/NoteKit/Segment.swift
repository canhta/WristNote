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
  /// Whether anything was said: a letter or a number somewhere. Without one
  /// there is nothing to write a Note from, whichever Engine writes (#123).
  public var hasWords: Bool {
    contains { $0.text.contains { $0.isLetter || $0.isNumber } }
  }
}
