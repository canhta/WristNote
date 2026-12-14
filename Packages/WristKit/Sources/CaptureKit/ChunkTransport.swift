import TransferKit

/// Moves finished Chunks off the Watch. The Recorder hands each Chunk over as
/// soon as it is closed and never deletes it: the Chunk's file is removed only
/// when the receiver acknowledges it through `ChunkStore.acknowledge`.
public protocol ChunkTransport: Sendable {
  func send(_ chunk: Chunk)
}
