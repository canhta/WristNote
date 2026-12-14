#if os(iOS)
  import Foundation
  import WatchConnectivity
  import os

  /// Receives the Watch's Chunks over WCSession file transfer. Each file is
  /// stored in the inbox before the delegate call returns (the system deletes
  /// it afterwards), receipted to the Watch by `transferUserInfo`, then handed
  /// on.
  public final class PhoneChunkLink: NSObject, WCSessionDelegate, Sendable {
    private let receiver: ChunkReceiver
    private let received: @Sendable (Chunk) -> Void
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "PhoneChunkLink")

    /// - Parameter received: Called with each newly stored Chunk; duplicates
    ///   are dropped.
    public init(inbox: ChunkInbox, received: @escaping @Sendable (Chunk) -> Void) {
      receiver = ChunkReceiver(inbox: inbox, receipts: SessionReceiptChannel())
      self.received = received
      super.init()
    }

    public func activate() {
      guard WCSession.isSupported() else { return }
      WCSession.default.delegate = self
      WCSession.default.activate()
    }

    public func session(_ session: WCSession, didReceive file: WCSessionFile) {
      do {
        guard let chunk = try receiver.receive(file: file.fileURL, metadata: file.metadata)
        else { return }
        logger.info(
          "Received Chunk \(chunk.metadata.noteID, privacy: .public)/\(chunk.metadata.sequence)")
        received(chunk)
      } catch {
        logger.error("A received file was not stored: \(error)")
      }
    }

    public func session(
      _ session: WCSession,
      activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) {
      if let error { logger.error("Session activation failed: \(error)") }
    }

    public func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The Wearer switched to another Watch: start a session with it.
    public func sessionDidDeactivate(_ session: WCSession) {
      session.activate()
    }
  }

  /// Receipts back to the Watch over the default WCSession's user-info queue.
  private struct SessionReceiptChannel: ChunkReceiptChannel {
    func send(_ receipts: [ChunkKey]) {
      WCSession.default.transferUserInfo(ChunkKey.receiptUserInfo(for: receipts))
    }
  }
#endif
