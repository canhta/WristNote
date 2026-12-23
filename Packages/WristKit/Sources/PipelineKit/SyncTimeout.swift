import Foundation
import TransferKit

/// How long the iPhone waits for more of a Recording before it finishes the
/// Note as partial. The Watch resends a Chunk it has no receipt for within
/// at most 10 minutes, and waits 15 minutes for an interrupted Recording to
/// resume before it sends the final Chunk; these waits outlast both. A Chunk
/// that still turns up later remakes the Note, or becomes a Note of its own
/// once that one's audio is deleted, so finishing early never loses audio.
public struct SyncTimeout: Hashable, Sendable {
  /// The wait once the final Chunk is in but a Chunk before it is missing.
  public let afterFinal: TimeInterval
  /// The wait while the final Chunk has not arrived, such as when the Watch
  /// app was suspended mid-Recording (issue #32).
  public let withoutFinal: TimeInterval

  public static let standard = SyncTimeout(afterFinal: 20 * 60, withoutFinal: 30 * 60)

  public init(afterFinal: TimeInterval, withoutFinal: TimeInterval) {
    self.afterFinal = afterFinal
    self.withoutFinal = withoutFinal
  }

  /// Whether a Recording whose newest Chunk arrived at `lastChunkAt` has
  /// waited long enough.
  func hasStalled(_ progress: ChunkInbox.Progress, lastChunkAt: Date, now: Date) -> Bool {
    let wait = progress.finalSequence == nil ? withoutFinal : afterFinal
    return now.timeIntervalSince(lastChunkAt) >= wait
  }
}
