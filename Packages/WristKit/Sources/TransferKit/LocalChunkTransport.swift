import Foundation
import NoteKit
import os

/// Moves Chunks recorded on the iPhone (or cut from an imported file) to the
/// iPhone's own pipeline, the way Watch Chunks reach it, in the order they
/// close. A Chunk is acknowledged to the Recorder's store only once the
/// pipeline has stored it; one the pipeline fails to take stays in the store
/// and is sent again by `Recorder.recoverStoredRecordings()` at the next launch.
public final class LocalChunkTransport: ChunkTransport {
  private let chunks: AsyncStream<Chunk>.Continuation

  /// - Parameters:
  ///   - receive: Hands a Chunk to the pipeline; returns once it is stored.
  ///   - acknowledge: Lets the Recorder's store delete the Chunk.
  public init(
    receive: @escaping @Sendable (Chunk) async throws -> Void,
    acknowledge: @escaping @Sendable (ChunkKey) throws -> Void
  ) {
    let (stream, continuation) = AsyncStream.makeStream(of: Chunk.self)
    chunks = continuation
    let logger = Logger(category: "LocalChunkTransport")
    Task {
      for await chunk in stream {
        let key = chunk.metadata.key
        do {
          try await receive(chunk)
          try acknowledge(key)
        } catch {
          logger.error(
            "Chunk \(key.noteID, privacy: .public)/\(key.sequence) stays for the next launch: \(error)"
          )
        }
      }
    }
  }

  deinit {
    chunks.finish()
  }

  public func send(_ chunk: Chunk) {
    chunks.yield(chunk)
  }
}
