import CaptureKit
import Synchronization
import TransferKit

/// Stands in for WatchConnectivity: records every Chunk handed to it.
final class InMemoryTransport: ChunkTransport {
  private struct State {
    var sent: [Chunk] = []
    var finalWaiters: [CheckedContinuation<Chunk, Never>] = []
  }

  private let state = Mutex(State())

  var sent: [Chunk] { state.withLock { $0.sent } }

  func send(_ chunk: Chunk) {
    let waiters = state.withLock { state in
      state.sent.append(chunk)
      guard chunk.metadata.isFinal else { return [CheckedContinuation<Chunk, Never>]() }
      defer { state.finalWaiters = [] }
      return state.finalWaiters
    }
    for waiter in waiters { waiter.resume(returning: chunk) }
  }

  /// Waits until the Recording's final Chunk has been handed over.
  func finalChunk() async -> Chunk {
    await withCheckedContinuation { continuation in
      let existing = state.withLock { state -> Chunk? in
        if let final = state.sent.last(where: \.metadata.isFinal) { return final }
        state.finalWaiters.append(continuation)
        return nil
      }
      if let existing { continuation.resume(returning: existing) }
    }
  }
}
