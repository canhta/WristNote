import Foundation
import NoteKit
import Synchronization
import os

/// Moves Chunks recorded on the iPhone (or cut from an imported file) to the
/// iPhone's own pipeline, the way Watch Chunks reach it: each on its own, so
/// none waits while the pipeline makes a Note of those before it. A Chunk is
/// acknowledged to the Recorder's store only once the pipeline has it; one the
/// pipeline fails to take, as when storage is full, stays in the store and is
/// handed over again every `retryDelay`, and by
/// `Recorder.recoverStoredRecordings()` at the next launch.
public final class LocalChunkTransport: ChunkTransport {
  /// Hands a Chunk to the pipeline and returns once it is done with it, which
  /// may be a whole Note later; calls the function it is given as soon as the
  /// Chunk is stored and its Note is in the list.
  public typealias Receive =
    @Sendable (_ chunk: Chunk, _ kept: @escaping @Sendable () -> Void) async throws -> Void

  private let receive: Receive
  private let retryDelay: Duration
  private let waiting: @Sendable (UUID, Bool) -> Void
  private let acknowledge: @Sendable (ChunkKey) throws -> Void
  /// The Chunks the pipeline has not been able to take yet.
  private let refused = Mutex<Set<ChunkKey>>([])
  /// One at a time: the last two Chunks of a Recording would both remove its
  /// folder.
  private let acknowledging = Mutex(())
  private let logger = Logger(category: "LocalChunkTransport")

  /// - Parameters:
  ///   - receive: Hands a Chunk to the pipeline.
  ///   - retryDelay: How long a Chunk the pipeline failed to take waits.
  ///   - waiting: Called with true when the pipeline first fails to take a
  ///     Chunk of a Recording, and with false once none of it waits.
  ///   - acknowledge: Lets the Recorder's store delete the Chunk.
  public init(
    receive: @escaping Receive,
    retryDelay: Duration = .seconds(5),
    waiting: @escaping @Sendable (UUID, Bool) -> Void = { _, _ in },
    acknowledge: @escaping @Sendable (ChunkKey) throws -> Void
  ) {
    self.receive = receive
    self.retryDelay = retryDelay
    self.waiting = waiting
    self.acknowledge = acknowledge
  }

  public func send(_ chunk: Chunk) {
    Task { [self] in
      guard await !isTaken(chunk) else { return }
      Task { [weak self, retryDelay] in
        guard (try? await Task.sleep(for: retryDelay)) != nil else { return }
        self?.sendAgain(chunk)
      }
    }
  }

  private func sendAgain(_ chunk: Chunk) {
    // A cancelled import or a deleted Note takes its Chunks away.
    guard FileManager.default.fileExists(atPath: chunk.file.path(percentEncoded: false)) else {
      settle(chunk.metadata.key)
      return
    }
    send(chunk)
  }

  private func isTaken(_ chunk: Chunk) async -> Bool {
    let key = chunk.metadata.key
    let isKept = Mutex(false)
    do {
      try await receive(chunk) { [weak self] in
        isKept.withLock { $0 = true }
        self?.settle(key)
      }
    } catch {
      logger.error(
        "Chunk \(key.noteID, privacy: .public)/\(key.sequence) was not taken yet: \(error)")
      if !isKept.withLock({ $0 }) { refuse(key) }
      return false
    }
    settle(key)
    do {
      try acknowledging.withLock { _ in try acknowledge(key) }
      return true
    } catch {
      // The pipeline has it: nothing waits for room.
      logger.error(
        "Chunk \(key.noteID, privacy: .public)/\(key.sequence) was not let go yet: \(error)")
      return false
    }
  }

  private func refuse(_ key: ChunkKey) {
    refused.withLock { refused in
      let isFirst = !refused.contains { $0.noteID == key.noteID }
      refused.insert(key)
      if isFirst { waiting(key.noteID, true) }
    }
  }

  private func settle(_ key: ChunkKey) {
    refused.withLock { refused in
      guard refused.remove(key) != nil, !refused.contains(where: { $0.noteID == key.noteID })
      else { return }
      waiting(key.noteID, false)
    }
  }
}
