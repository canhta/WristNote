/// How the Watch encodes each Chunk of a Recording: AAC, mono, 16 kHz, ~32 kbps,
/// rotated every 30 s with no gap.
public struct ChunkFormat: Hashable, Sendable {
  public let durationMilliseconds: Int
  public let sampleRate: Double
  public let channelCount: Int
  public let bitRate: Int

  public static let standard = ChunkFormat(
    durationMilliseconds: 30_000,
    sampleRate: 16_000,
    channelCount: 1,
    bitRate: 32_000
  )

  /// How long `frames` samples last, rounded down.
  func milliseconds(frames: Int) -> Int {
    Int((Double(frames) * 1_000 / sampleRate).rounded(.down))
  }

  func frames(milliseconds: Int) -> Int {
    Int((Double(milliseconds) * sampleRate / 1_000).rounded(.down))
  }
}
