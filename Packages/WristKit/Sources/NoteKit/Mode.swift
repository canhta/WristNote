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
    known(durationMilliseconds: durationMilliseconds)
      ?? (classification == .lecture ? .lecture : .meeting)
  }

  /// The Mode as far as it is known before the Engine runs: a Mode the
  /// Wearer chose, or memo for an auto Recording up to
  /// `autoMemoLimitMilliseconds`; nil for a longer auto Recording, which
  /// waits for the Engine's classification.
  public func known(durationMilliseconds: Int) -> Mode? {
    guard self == .auto else { return self }
    return durationMilliseconds <= Self.autoMemoLimitMilliseconds ? .memo : nil
  }
}

extension Mode {
  /// Whether a Recording in this Mode tells the people around the Wearer that
  /// it is recording, with a start sound. A meeting is the Mode in which other
  /// people speak, and the one the Wearer chooses on purpose; a memo is the
  /// Wearer alone, and `auto` is not known to be a meeting until afterwards.
  public var givesStartNotice: Bool { self == .meeting }
}
