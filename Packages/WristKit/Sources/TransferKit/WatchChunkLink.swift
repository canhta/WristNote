#if os(watchOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Carries the Watch's Chunks over WCSession file transfer and takes the
  /// iPhone's receipts from its user-info queue. Owns the `ChunkSender`,
  /// which the Recorder uses as its transport. Notes, their statuses and the
  /// Wearer's Double Tap settings arrive on the same user-info queue, and
  /// deletions, retries and delivery requests go back on it.
  public final class WatchChunkLink: NSObject, WCSessionDelegate, Sendable {
    public let sender: ChunkSender
    private let fileLocation: @Sendable (ChunkKey) -> URL
    private let inbox: WatchInbox
    private let evidence: EvidenceClipStore
    private let evidenceChanged: @Sendable (UUID) -> Void
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "WatchChunkLink")

    /// - Parameters:
    ///   - fileLocation: Where a Chunk's audio lives on the Watch, so a retry
    ///     after relaunch resends the Watch's own copy.
    ///   - acknowledge: Removes a Chunk the iPhone has stored.
    ///   - summaryArrived: Called with each Note, or Note status, the iPhone
    ///     sends.
    ///   - settingsArrived: Called with the Wearer's Double Tap settings.
    ///   - promptArrived: Called when the iPhone offers a Recording.
    ///   - evidence: Where the Evidence clips the iPhone sends are kept.
    ///   - evidenceChanged: Called with a Note whose clips arrived or expired.
    public init(
      fileLocation: @escaping @Sendable (ChunkKey) -> URL,
      acknowledge: @escaping @Sendable (ChunkKey) throws -> Void,
      summaryArrived: @escaping @Sendable (NoteSummary) -> Void,
      settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void,
      promptArrived: @escaping @Sendable (RecordPrompt) -> Void,
      evidence: EvidenceClipStore,
      evidenceChanged: @escaping @Sendable (UUID) -> Void
    ) {
      let sender = ChunkSender(session: SessionFileTransfer(), acknowledge: acknowledge)
      self.sender = sender
      self.fileLocation = fileLocation
      self.evidence = evidence
      self.evidenceChanged = evidenceChanged
      let logger = logger
      inbox = WatchInbox(
        receiptsArrived: { sender.receiptsArrived($0) },
        summaryArrived: summaryArrived,
        settingsArrived: settingsArrived,
        evidenceExpired: { noteID in
          do {
            try evidence.expire(noteID: noteID)
            logger.info("Evidence of note \(noteID, privacy: .public) expired")
          } catch {
            logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
          }
          evidenceChanged(noteID)
        },
        promptArrived: promptArrived
      )
      super.init()
    }

    public func activate() {
      guard WCSession.isSupported() else { return }
      WCSession.default.delegate = self
      WCSession.default.activate()
    }

    public func session(
      _ session: WCSession,
      activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) {
      guard activationState == .activated else {
        logger.error("Session not activated: \(String(describing: error))")
        return
      }
      sender.sessionActivated(
        outstanding: session.outstandingFileTransfers.compactMap { chunk(in: $0.file) })
    }

    public func session(
      _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?
    ) {
      guard let chunk = chunk(in: fileTransfer.file) else {
        logger.error("A finished transfer carried no Chunk metadata")
        return
      }
      sender.transferFinished(chunk, error: error)
    }

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
      inbox.receive(userInfo)
    }

    /// Asks the iPhone to deliver a Note to a Destination.
    /// The request waits in the user-info queue until the iPhone is in range.
    public func requestDelivery(_ request: DeliveryRequest) {
      guard WCSession.default.activationState == .activated else {
        logger.error(
          "Delivery of note \(request.noteID, privacy: .public) not sent: session inactive")
        return
      }
      WCSession.default.transferUserInfo(request.userInfo)
    }

    /// An Evidence clip from the iPhone. It is moved into the store before
    /// this returns, because the system deletes the file afterwards.
    public func session(_ session: WCSession, didReceive file: WCSessionFile) {
      guard let key = EvidenceClipKey(transferMetadata: file.metadata) else {
        logger.error("A received file was not an Evidence clip")
        return
      }
      do {
        try evidence.save(moving: file.fileURL, as: key)
        evidenceChanged(key.noteID)
      } catch {
        logger.error(
          "Evidence clip \(key.item) of note \(key.noteID, privacy: .public) not kept: \(error)")
      }
    }

    /// Asks the iPhone to delete a Note the Wearer deleted on the Watch. The
    /// request waits in the user-info queue until the iPhone is in range.
    public func requestDeletion(noteID: UUID) {
      guard WCSession.default.activationState == .activated else {
        logger.error("Deletion of note \(noteID, privacy: .public) not sent: session inactive")
        return
      }
      WCSession.default.transferUserInfo(NoteSummary.deletionUserInfo(noteID: noteID))
    }

    /// Asks the iPhone to retry a failed Note. The request waits in the
    /// user-info queue until the iPhone is in range.
    public func requestRetry(noteID: UUID) {
      guard WCSession.default.activationState == .activated else {
        logger.error("Retry of note \(noteID, privacy: .public) not sent: session inactive")
        return
      }
      WCSession.default.transferUserInfo(NoteSummary.retryUserInfo(noteID: noteID))
    }

    public func sessionReachabilityDidChange(_ session: WCSession) {
      if session.isReachable { sender.counterpartBecameReachable() }
    }

    private func chunk(in file: WCSessionFile) -> Chunk? {
      guard let metadata = try? ChunkMetadata(transferMetadata: file.metadata) else { return nil }
      return Chunk(metadata: metadata, file: fileLocation(metadata.key))
    }
  }

  /// `FileTransferSession` over the default WCSession.
  private struct SessionFileTransfer: FileTransferSession {
    func transferFile(_ chunk: Chunk) {
      WCSession.default.transferFile(chunk.file, metadata: chunk.metadata.transferMetadata)
    }
  }
#endif
