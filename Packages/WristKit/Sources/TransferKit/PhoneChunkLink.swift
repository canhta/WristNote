#if os(iOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Receives the Watch's Chunks over WCSession file transfer. Each file is
  /// stored in the inbox before the delegate call returns (the system deletes
  /// it afterwards), receipted to the Watch by `transferUserInfo`, then handed
  /// on. Takes the Watch's requests to delete, retry or deliver a Note from
  /// the same user-info queue.
  public final class PhoneChunkLink: NSObject, WCSessionDelegate, Sendable {
    private let receiver: ChunkReceiver
    private let received: @Sendable (Chunk) -> Void
    private let deletionRequested: @Sendable (UUID) -> Void
    private let sessionReady: @Sendable () -> Void
    private let retryRequested: @Sendable (UUID) -> Void
    private let deliveryRequested: @Sendable (DeliveryRequest) -> Void
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "PhoneChunkLink")

    /// - Parameter received: Called with each newly stored Chunk; duplicates
    ///   are dropped.
    /// - Parameter deletionRequested: Called with each Note the Wearer deleted
    ///   on the Watch.
    /// - Parameter retryRequested: Called with each failed Note the Wearer
    ///   asked to retry on the Watch.
    /// - Parameter deliveryRequested: Called with each delivery the Wearer
    ///   asked for on the Watch.
    /// - Parameter sessionReady: Called whenever the session can reach a
    ///   Watch app: after activation, and when a Watch app is installed.
    public init(
      inbox: ChunkInbox,
      received: @escaping @Sendable (Chunk) -> Void,
      deletionRequested: @escaping @Sendable (UUID) -> Void,
      retryRequested: @escaping @Sendable (UUID) -> Void,
      deliveryRequested: @escaping @Sendable (DeliveryRequest) -> Void,
      sessionReady: @escaping @Sendable () -> Void
    ) {
      receiver = ChunkReceiver(inbox: inbox, receipts: SessionReceiptChannel())
      self.received = received
      self.deletionRequested = deletionRequested
      self.sessionReady = sessionReady
      self.retryRequested = retryRequested
      self.deliveryRequested = deliveryRequested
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

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
      if let noteID = NoteSummary.deletion(in: userInfo) {
        logger.info("Watch deleted note \(noteID, privacy: .public)")
        deletionRequested(noteID)
      }
      if let noteID = NoteSummary.retry(in: userInfo) {
        logger.info("Watch asked to retry note \(noteID, privacy: .public)")
        retryRequested(noteID)
      }
      if let request = DeliveryRequest(in: userInfo) {
        logger.info(
          "Watch asked for note \(request.noteID, privacy: .public) to go to \(request.destination, privacy: .public)"
        )
        deliveryRequested(request)
      }
    }

    public func session(
      _ session: WCSession,
      activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) {
      if let error { logger.error("Session activation failed: \(error)") }
      if activationState == .activated { sessionReady() }
    }

    public func sessionWatchStateDidChange(_ session: WCSession) {
      if session.activationState == .activated, session.isWatchAppInstalled { sessionReady() }
    }

    public func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The Wearer switched to another Watch: start a session with it.
    public func sessionDidDeactivate(_ session: WCSession) {
      session.activate()
    }
  }

  /// Messages to the Watch over the default WCSession's user-info queue. Sends
  /// nothing while there is no Watch app to receive it.
  public struct SessionUserInfoChannel: UserInfoChannel {
    public init() {}

    public func send(_ userInfo: [String: Any]) {
      let session = WCSession.default
      guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
        session.isWatchAppInstalled
      else { return }
      session.transferUserInfo(userInfo)
    }
  }

  /// Receipts back to the Watch over the default WCSession's user-info queue.
  private struct SessionReceiptChannel: ChunkReceiptChannel {
    func send(_ receipts: [ChunkKey]) {
      WCSession.default.transferUserInfo(ChunkKey.receiptUserInfo(for: receipts))
    }
  }
#endif
