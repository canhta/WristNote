import Foundation
import Synchronization
import TransferKit

/// Stands in for WCSession: queues every file transfer the sender starts and
/// lets the test decide how each one ends.
final class InMemorySession: FileTransferSession {
  struct Failure: Error {}

  private struct State {
    var transfers: [Chunk] = []
    var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
  }

  private let state = Mutex(State())

  /// Every transfer started, in order, including retries.
  var transfers: [Chunk] { state.withLock { $0.transfers } }

  func transferFile(_ chunk: Chunk) {
    let ready = state.withLock { state in
      state.transfers.append(chunk)
      let count = state.transfers.count
      let ready = state.waiters.filter { $0.count <= count }.map(\.continuation)
      state.waiters.removeAll { $0.count <= count }
      return ready
    }
    for waiter in ready { waiter.resume() }
  }

  /// Waits until at least `count` transfers have started.
  func waitForTransfers(_ count: Int) async {
    await withCheckedContinuation { continuation in
      let done = state.withLock { state -> Bool in
        if state.transfers.count >= count { return true }
        state.waiters.append((count, continuation))
        return false
      }
      if done { continuation.resume() }
    }
  }
}

/// Stands in for the iPhone's transferUserInfo back to the Watch: hands each
/// batch of receipts straight to the sender and remembers it.
final class ReceiptRelay: ChunkReceiptChannel {
  private let sender: ChunkSender
  private let batches = Mutex<[[ChunkKey]]>([])

  init(sender: ChunkSender) {
    self.sender = sender
  }

  var sent: [[ChunkKey]] { batches.withLock { $0 } }

  func send(_ receipts: [ChunkKey]) {
    batches.withLock { $0.append(receipts) }
    sender.receiptsArrived(receipts)
  }
}
