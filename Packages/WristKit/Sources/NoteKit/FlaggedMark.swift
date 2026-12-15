/// A moment the Wearer flagged with a Mark, summarised from what was said
/// around it. The Evidence cites the Segments within `windowMilliseconds`
/// either side of the Mark and its timestamp is the Mark itself.
public struct FlaggedMark: Codable, Hashable, Sendable {
  /// How far either side of a Mark the summary reaches.
  public static let windowMilliseconds = 20_000

  /// Where a flagged Mark's Evidence replay sits among a Note's replays:
  /// after the Items', by position in the Note.
  public static func evidenceIndex(at position: Int, itemCount: Int) -> Int {
    itemCount + position
  }

  public var summary: String
  public var evidence: Evidence

  /// The Mark's time in milliseconds from the start of the Recording.
  public var markMilliseconds: Int { evidence.timestampMilliseconds }

  public init(summary: String, evidence: Evidence) {
    self.summary = summary
    self.evidence = evidence
  }
}
