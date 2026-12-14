#if os(iOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Receives the Watch's Chunks over WCSession file transfer. Each file is
  /// stored in the inbox before the delegate call returns (the system deletes
  /// it afterwards), receipted to the Watch by `transferUserInfo`, then handed
  /// on. Takes the Watch's requests to delete a Note from the same user-info
  /// queue.
  public final class PhoneChunkLink: NSObject, WCSessionDelegate, Sendable {
    private let receiver: ChunkReceiver
    private let received: @Sendable (Chunk) -> Void
    private let deletionRequested: @Sendable (UUID) -> Void
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "PhoneChunkLink")

    /// - Parameter received: Called with each newly stored Chunk; duplicates
    ///   are dropped.
    /// - Parameter deletionRequested: Called with each Note the Wearer deleted
    ///   on the Watch.
    public init(
      inbox: ChunkInbox,
      received: @escaping @Sendable (Chunk) -> Void,
      deletionRequested: @escaping @Sendable (UUID) -> Void
    ) {
      receiver = ChunkReceiver(inbox: inbox, receipts: SessionReceiptChannel())
      self.received = received
      self.deletionRequested = deletionRequested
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
    }

    /// An Evidence clip reached the Watch, or failed to: either way the
    /// iPhone's copy is done with, since the Recording audio stays here.
    public func session(
      _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?
    ) {
      guard let key = EvidenceClipKey(transferMetadata: fileTransfer.file.metadata) else { return }
      if let error {
        logger.error(
          "Evidence clip \(key.item) of note \(key.noteID, privacy: .public) not delivered: \(error)"
        )
      }
      do {
        try FileManager.default.removeItem(at: fileTransfer.file.fileURL)
      } catch {
        logger.error(
          "Evidence clip \(key.item) of note \(key.noteID, privacy: .public) not removed")
      }
    }

    /// Tells the Watch a Note's Recording audio is gone, so it deletes that
    /// Note's Evidence clips. The message waits in the user-info queue until
    /// delivered; before the session is active it waits in the app's
    /// defaults, and goes once activation completes.
    public static func sendEvidenceExpiry(noteID: UUID) {
      guard WCSession.isSupported() else { return }
      guard WCSession.default.activationState == .activated else {
        let pending = UserDefaults.standard.stringArray(forKey: pendingExpiriesKey) ?? []
        UserDefaults.standard.set(pending + [noteID.uuidString], forKey: pendingExpiriesKey)
        return
      }
      WCSession.default.transferUserInfo(EvidenceClipKey.expiryUserInfo(noteID: noteID))
    }

    private static let pendingExpiriesKey = "pendingEvidenceExpiries"

    private static func sendPendingExpiries(over session: WCSession) {
      let pending = UserDefaults.standard.stringArray(forKey: pendingExpiriesKey) ?? []
      UserDefaults.standard.removeObject(forKey: pendingExpiriesKey)
      for noteID in pending.compactMap(UUID.init(uuidString:)) {
        session.transferUserInfo(EvidenceClipKey.expiryUserInfo(noteID: noteID))
      }
    }

    public func session(
      _ session: WCSession,
      activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) {
      if let error { logger.error("Session activation failed: \(error)") }
      if activationState == .activated { Self.sendPendingExpiries(over: session) }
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
