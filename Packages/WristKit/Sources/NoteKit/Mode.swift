/// What kind of Recording it is, chosen at start or inferred afterwards (`auto`).
public enum Mode: String, CaseIterable, Codable, Hashable, Sendable {
  case memo
  case meeting
  case lecture
  case auto

  /// An auto Recording this long or shorter is a memo.
  public static let autoMemoLimitMilliseconds = 120_000

  /// The Mode a Recording made in this Mode ends up with: a Mode the Wearer
  /// chose stays; auto becomes memo up to `autoMemoLimitMilliseconds`, and
  /// otherwise the Engine's `classification`: lecture, or else meeting.
  public func resolved(durationMilliseconds: Int, classification: Mode) -> Mode {
    guard self == .auto else { return self }
    if durationMilliseconds <= Self.autoMemoLimitMilliseconds { return .memo }
    return classification == .lecture ? .lecture : .meeting
  }
}
