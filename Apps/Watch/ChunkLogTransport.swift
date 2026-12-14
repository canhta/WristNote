import CaptureKit
import TransferKit
import os

/// Keeps every Chunk on the Watch and logs its metadata (IDs and durations
/// only). Nothing acknowledges these Chunks, so none is deleted; the
/// WatchConnectivity transport (#6) takes this one's place.
struct ChunkLogTransport: ChunkTransport {
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "Chunks")

  func send(_ chunk: Chunk) {
    let metadata = chunk.metadata
    logger.info(
      "Chunk \(metadata.noteID, privacy: .public)/\(metadata.sequence) start \(metadata.startMilliseconds) ms, \(metadata.durationMilliseconds) ms, final \(metadata.isFinal)"
    )
  }
}
