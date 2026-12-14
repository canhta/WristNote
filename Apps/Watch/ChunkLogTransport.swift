import CaptureKit
import os

/// Keeps every Chunk on the Watch and logs its metadata (IDs and durations
/// only). Nothing acknowledges these Chunks, so none is deleted; the
/// WatchConnectivity transport (#6) takes this one's place.
struct ChunkLogTransport: ChunkTransport {
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "Chunks")

  func send(_ chunk: Chunk) {
    logger.info(
      "Chunk \(chunk.noteID, privacy: .public)/\(chunk.sequence) start \(chunk.startMilliseconds) ms, \(chunk.durationMilliseconds) ms, final \(chunk.isFinal)"
    )
  }
}
