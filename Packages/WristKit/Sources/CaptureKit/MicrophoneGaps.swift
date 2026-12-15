/// Missing microphone audio between consecutive buffers, measured from the
/// time each buffer was captured. A buffer that starts later than the one
/// before it ended leaves a gap; one over a second long is a long gap, which
/// a Recording must never have (spike S1).
struct MicrophoneGaps: Sendable {
  /// A gap longer than this is a long gap.
  static let longGapMilliseconds = 1_000

  private(set) var longGaps = 0
  private(set) var longestMilliseconds = 0
  private(set) var missingMilliseconds = 0
  private(set) var capturedMilliseconds = 0
  private var expectedNextSeconds: Double?
  private var capturedSeconds = 0.0

  /// Records a buffer of `frames` captured at `capturedAtSeconds` on the host
  /// clock. Returns the gap before it, in milliseconds, when that gap is long.
  mutating func buffer(capturedAtSeconds: Double, frames: Int, sampleRate: Double) -> Int? {
    let duration = Double(frames) / sampleRate
    defer {
      expectedNextSeconds = capturedAtSeconds + duration
      capturedSeconds += duration
      capturedMilliseconds = Int((capturedSeconds * 1000).rounded())
    }
    guard let expected = expectedNextSeconds else { return nil }
    let gap = max(0, Int(((capturedAtSeconds - expected) * 1000).rounded()))
    missingMilliseconds += gap
    longestMilliseconds = max(longestMilliseconds, gap)
    guard gap > Self.longGapMilliseconds else { return nil }
    longGaps += 1
    return gap
  }
}
