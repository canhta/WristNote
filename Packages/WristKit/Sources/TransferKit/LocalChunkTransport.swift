import Foundation
import NoteKit
import os

/// Moves Chunks recorded on the iPhone (or cut from an imported file) to the
/// iPhone's own pipeline, the way Watch Chunks reach it, in the order they
/// close. A Chunk is acknowledged to the Recorder's store only once the
/// pipeline has stored it; one the pipeline fails to take, as when storage is
/// full, stays in the store and is handed over again every `retryDelay`, and by
/// `Recorder.recoverStoredRecordings()` at the next launch.
public final class LocalChunkTransport: ChunkTransport {
  private let chunks: AsyncStream<Chunk>.Continuation

  /// - Parameters:
  ///   - receive: Hands a Chunk to the pipeline; returns once it is stored.
  ///   - retryDelay: How long a Chunk the pipeline failed to take waits;
  ///     those after it go ahead.
  ///   - waiting: Called with true when the pipeline first fails to take a
  ///     Chunk of a Recording, and with false once none of it waits.
  ///   - acknowledge: Lets the Recorder's store delete the Chunk.
  public init(
    receive: @escaping @Sendable (Chunk) async throws -> Void,
    retryDelay: Duration = .seconds(5),
    waiting: @escaping @Sendable (UUID, Bool) -> Void = { _, _ in },
    acknowledge: @escaping @Sendable (ChunkKey) throws -> Void
  ) {
    let (stream, continuation) = AsyncStream.makeStream(of: Chunk.self)
    chunks = continuation
    let logger = Logger(category: "LocalChunkTransport")
    Task {
      var refused: Set<ChunkKey> = []
      func settle(_ key: ChunkKey) {
        guard refused.remove(key) != nil, !refused.contains(where: { $0.noteID == key.noteID })
        else { return }
        waiting(key.noteID, false)
      }
      for await chunk in stream {
        let key = chunk.metadata.key
        // A cancelled import or a deleted Note takes its Chunks away.
        if refused.contains(key),
          !FileManager.default.fileExists(atPath: chunk.file.path(percentEncoded: false))
        {
          settle(key)
          continue
        }
        do {
          try await receive(chunk)
          settle(key)
          try acknowledge(key)
        } catch {
          let isFirst = !refused.contains { $0.noteID == key.noteID }
          refused.insert(key)
          if isFirst { waiting(key.noteID, true) }
          logger.error(
            "Chunk \(key.noteID, privacy: .public)/\(key.sequence) was not taken yet: \(error)")
          Task {
            guard (try? await Task.sleep(for: retryDelay)) != nil else { return }
            continuation.yield(chunk)
          }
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
