#if os(watchOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Carries the Watch's Chunks over WCSession file transfer and takes the
  /// iPhone's receipts from its user-info queue. Owns the `ChunkSender`,
  /// which the Recorder uses as its transport. Notes, their statuses and the
  /// Wearer's Double Tap settings arrive on the same user-info queue, and
  /// deletions, retries, delivery requests and questions about a Note go back
  /// on it. The answer to a question comes back the same way, its Evidence
  /// clips as files.
  public final class WatchChunkLink: NSObject, WCSessionDelegate, Sendable {
    public let sender: ChunkSender
    private let fileLocation: @Sendable (ChunkKey) -> URL
    private let inbox: WatchInbox
    private let evidence: ClipStore
    private let evidenceChanged: @Sendable (UUID) -> Void
    private let answerClips: ClipStore
    private let answerClipArrived: @Sendable (AnswerClipMetadata) -> Void
    /// The Wearer's requests about a Note, kept until the session can send.
    private let requests = UserInfoOutbox(
      session: DefaultUserInfoSession(), key: "pendingWatchRequests")
    private let logger = Logger(category: "WatchChunkLink")

    /// - Parameters:
    ///   - fileLocation: Where a Chunk's audio lives on the Watch, so a retry
    ///     after relaunch resends the Watch's own copy.
    ///   - acknowledge: Removes a Chunk the iPhone has stored.
    ///   - noteArrived: Called with each Note, or Note status, the iPhone
    ///     sends.
    ///   - settingsArrived: Called with the Wearer's Double Tap settings.
    ///   - promptArrived: Called when the iPhone offers a Recording.
    ///   - deliveryArrived: Called with whether a delivery the Wearer asked
    ///     for reached its Destination.
    ///   - templateNamesArrived: Called with the latest Template names the
    ///     iPhone sent, also on launch, from the last context it left.
    ///   - replyArrived: Called with each answer the iPhone sends.
    ///   - evidence: Where the Evidence clips the iPhone sends are kept.
    ///   - evidenceChanged: Called with a Note whose clips arrived or expired.
    ///   - answerClips: Where the clips of an answer's Evidence are kept.
    ///   - answerClipArrived: Called once a clip is in `answerClips`.
    public init(
      fileLocation: @escaping @Sendable (ChunkKey) -> URL,
      acknowledge: @escaping @Sendable (ChunkKey) throws -> Void,
      noteArrived: @escaping @Sendable (WatchNote) -> Void,
      settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void,
      promptArrived: @escaping @Sendable (RecordPrompt) -> Void,
      deliveryArrived: @escaping @Sendable (DeliveryResult) -> Void,
      templateNamesArrived: @escaping @Sendable (WatchTemplateNames) -> Void,
      replyArrived: @escaping @Sendable (QuestionReply) -> Void,
      evidence: ClipStore,
      evidenceChanged: @escaping @Sendable (UUID) -> Void,
      answerClips: ClipStore,
      answerClipArrived: @escaping @Sendable (AnswerClipMetadata) -> Void
    ) {
      let sender = ChunkSender(session: SessionFileTransfer(), acknowledge: acknowledge)
      self.sender = sender
      self.fileLocation = fileLocation
      self.evidence = evidence
      self.evidenceChanged = evidenceChanged
      self.answerClips = answerClips
      self.answerClipArrived = answerClipArrived
      let logger = logger
      inbox = WatchInbox(
        receiptsArrived: { sender.receiptsArrived($0) },
        noteArrived: noteArrived,
        settingsArrived: settingsArrived,
        replyArrived: replyArrived,
        evidenceExpired: { noteID in
          do {
            try evidence.expire(folder: noteID)
            logger.info("Evidence of note \(noteID, privacy: .public) expired")
          } catch {
            logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
          }
          evidenceChanged(noteID)
        },
        promptArrived: promptArrived,
        deliveryArrived: deliveryArrived,
        templateNamesArrived: templateNamesArrived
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
      requests.sessionActivated()
      inbox.receive(applicationContext: session.receivedApplicationContext)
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

    public func session(
      _ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]
    ) {
      inbox.receive(applicationContext: applicationContext)
    }

    /// Asks the iPhone to deliver a Note to a Destination. The request waits
    /// for the session to activate, then in the user-info queue until the
    /// iPhone is in range.
    public func requestDelivery(_ request: DeliveryRequest) {
      requests.send(request.userInfo)
    }

    /// A clip from the iPhone: of an Item's Evidence, or of an answer's. It
    /// is moved into its store before this returns, because the system
    /// deletes the file afterwards.
    public func session(_ session: WCSession, didReceive file: WCSessionFile) {
      if let clip = AnswerClipMetadata(transferMetadata: file.metadata) {
        do {
          try answerClips.save(moving: file.fileURL, as: clip)
          answerClipArrived(clip)
        } catch {
          logger.error("Clip for answer \(clip.questionID, privacy: .public) not stored: \(error)")
        }
        return
      }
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

    /// Sends a question about a Note to the iPhone. It waits in the user-info
    /// queue until the iPhone is in range. False when the session is not active.
    public func sendQuestion(_ question: Question) -> Bool {
      guard WCSession.default.activationState == .activated else {
        logger.error("Question \(question.questionID, privacy: .public) not sent: session inactive")
        return false
      }
      WCSession.default.transferUserInfo(question.userInfo)
      return true
    }

    /// Asks the iPhone to delete a Note the Wearer deleted on the Watch. The
    /// request waits for the session to activate, then in the user-info
    /// queue until the iPhone is in range.
    public func requestDeletion(noteID: UUID) {
      requests.send(WatchNote.deletionUserInfo(noteID: noteID))
    }

    /// Asks the iPhone to retry a failed Note. The request waits for the
    /// session to activate, then in the user-info queue until the iPhone is
    /// in range.
    public func requestRetry(noteID: UUID) {
      requests.send(WatchNote.retryUserInfo(noteID: noteID))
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
