import Foundation
import Synchronization
import os

/// The Watch's side of a file-transfer session, such as WCSession.
public protocol FileTransferSession: Sendable {
  /// Queues the Chunk's file and metadata for delivery to the iPhone. The
  /// outcome comes back through `ChunkSender.transferFinished`.
  func transferFile(_ chunk: Chunk)
}

/// How far one Recording's Chunks have got to the iPhone: "Syncing x/y".
public struct SyncProgress: Hashable, Sendable {
  public let noteID: UUID
  /// Chunks the iPhone has received (x).
  public let deliveredChunks: Int
  /// Chunks handed over for sending so far (y).
  public let sentChunks: Int
  /// The Recording's final Chunk has been handed over, so `sentChunks` is the total.
  public let isFinalSent: Bool

  public init(noteID: UUID, deliveredChunks: Int, sentChunks: Int, isFinalSent: Bool) {
    self.noteID = noteID
    self.deliveredChunks = deliveredChunks
    self.sentChunks = sentChunks
    self.isFinalSent = isFinalSent
  }

  /// Every Chunk of the finished Recording is on the iPhone.
  public var isComplete: Bool {
    isFinalSent && deliveredChunks == sentChunks
  }
}

/// Sends each Chunk to the iPhone and acknowledges it once the transfer
/// reports success, which is the only moment its audio may leave the Watch.
///
/// Chunks handed over before the session is activated wait for it. A failed
/// transfer is retried after a delay that doubles with each failure, or at
/// once when the iPhone comes back in range.
public final class ChunkSender: ChunkTransport {
  private struct Tally {
    var sent: Set<Int> = []
    var delivered: Set<Int> = []
    var finalSequence: Int?

    func progress(noteID: UUID) -> SyncProgress {
      SyncProgress(
        noteID: noteID,
        deliveredChunks: delivered.count,
        sentChunks: sent.count,
        isFinalSent: finalSequence != nil
      )
    }
  }

  private struct State {
    var isActivated = false
    /// Chunks handed over before the session could take them.
    var waiting: [ChunkKey: Chunk] = [:]
    /// Chunks whose last transfer failed, waiting for a retry.
    var failed: [ChunkKey: Chunk] = [:]
    var failures: [ChunkKey: Int] = [:]
    var retries: [ChunkKey: Task<Void, Never>] = [:]
    var tallies: [UUID: Tally] = [:]
  }

  /// Every change to a Recording's progress, in order. One consumer.
  public let progressUpdates: AsyncStream<SyncProgress>

  private let session: any FileTransferSession
  private let acknowledge: @Sendable (ChunkKey) throws -> Void
  private let startWaiting: @Sendable (Duration) -> @Sendable () async throws -> Void
  private let retryDelay: Duration
  private let maximumRetryDelay: Duration
  private let updates: AsyncStream<SyncProgress>.Continuation
  private let state = Mutex(State())
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "ChunkSender")

  /// - Parameter acknowledge: Removes an acknowledged Chunk from the Watch.
  public init<C: Clock<Duration>>(
    session: any FileTransferSession,
    clock: C = ContinuousClock(),
    retryDelay: Duration = .seconds(5),
    maximumRetryDelay: Duration = .seconds(300),
    acknowledge: @escaping @Sendable (ChunkKey) throws -> Void
  ) {
    self.session = session
    self.acknowledge = acknowledge
    self.retryDelay = retryDelay
    self.maximumRetryDelay = maximumRetryDelay
    startWaiting = { delay in
      let deadline = clock.now.advanced(by: delay)
      return { try await clock.sleep(until: deadline, tolerance: nil) }
    }
    (progressUpdates, updates) = AsyncStream.makeStream()
  }

  deinit {
    updates.finish()
  }

  public func send(_ chunk: Chunk) {
    let isActivated = state.withLock { state in
      count(chunk.metadata, in: &state)
      if !state.isActivated { state.waiting[chunk.metadata.key] = chunk }
      return state.isActivated
    }
    if isActivated { session.transferFile(chunk) }
  }

  /// The session can transfer files. `outstanding` are transfers the session
  /// still holds from before the app relaunched; they need no resending.
  public func sessionActivated(outstanding: [Chunk]) {
    let waiting = state.withLock { state in
      for chunk in outstanding { count(chunk.metadata, in: &state) }
      state.isActivated = true
      defer { state.waiting = [:] }
      return Self.inOrder(state.waiting.values)
    }
    for chunk in waiting { session.transferFile(chunk) }
  }

  /// The iPhone is reachable again: failed Chunks are resent without waiting.
  public func counterpartBecameReachable() {
    let failed = state.withLock { state -> [Chunk] in
      guard state.isActivated else { return [] }
      for retry in state.retries.values { retry.cancel() }
      state.retries = [:]
      defer { state.failed = [:] }
      return Self.inOrder(state.failed.values)
    }
    for chunk in failed { session.transferFile(chunk) }
  }

  /// A transfer ended. Success acknowledges the Chunk; failure schedules a retry.
  public func transferFinished(_ chunk: Chunk, error: (any Error)?) {
    let key = chunk.metadata.key
    if error != nil {
      scheduleRetry(of: chunk)
      return
    }
    do {
      try acknowledge(key)
    } catch {
      logger.error(
        "Chunk \(key.noteID, privacy: .public)/\(key.sequence) was not removed: \(error)")
    }
    state.withLock { state in
      state.failures[key] = nil
      count(chunk.metadata, in: &state)
      var tally = state.tallies[key.noteID] ?? Tally()
      guard tally.delivered.insert(key.sequence).inserted else { return }
      state.tallies[key.noteID] = tally
      updates.yield(tally.progress(noteID: key.noteID))
    }
  }

  public func progress(noteID: UUID) -> SyncProgress? {
    state.withLock { $0.tallies[noteID]?.progress(noteID: noteID) }
  }

  private func scheduleRetry(of chunk: Chunk) {
    let key = chunk.metadata.key
    let delay = state.withLock { state -> Duration in
      let failures = (state.failures[key] ?? 0) + 1
      state.failures[key] = failures
      state.failed[key] = chunk
      let doubled = retryDelay * (1 << min(failures - 1, 16))
      return min(doubled, maximumRetryDelay)
    }
    logger.info(
      "Chunk \(key.noteID, privacy: .public)/\(key.sequence) transfer failed, retry in \(delay)")
    let waitForDeadline = startWaiting(delay)
    let retry = Task { [weak self] in
      do {
        try await waitForDeadline()
      } catch {
        return
      }
      self?.retry(key)
    }
    state.withLock { state in
      state.retries[key]?.cancel()
      state.retries[key] = retry
    }
  }

  private func retry(_ key: ChunkKey) {
    let chunk = state.withLock { state -> Chunk? in
      state.retries[key] = nil
      return state.failed.removeValue(forKey: key)
    }
    if let chunk { session.transferFile(chunk) }
  }

  /// Adds the Chunk to its Recording's tally, publishing any change.
  private func count(_ metadata: ChunkMetadata, in state: inout State) {
    var tally = state.tallies[metadata.noteID] ?? Tally()
    let isNew = tally.sent.insert(metadata.sequence).inserted
    if metadata.isFinal { tally.finalSequence = metadata.sequence }
    state.tallies[metadata.noteID] = tally
    if isNew { updates.yield(tally.progress(noteID: metadata.noteID)) }
  }

  private static func inOrder(_ chunks: some Sequence<Chunk>) -> [Chunk] {
    chunks.sorted {
      ($0.metadata.noteID.uuidString, $0.metadata.sequence)
        < ($1.metadata.noteID.uuidString, $1.metadata.sequence)
    }
  }
}
