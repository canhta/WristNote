#if os(watchOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Carries the Watch's Chunks over WCSession file transfer and takes the
  /// iPhone's receipts from its user-info queue. Owns the `ChunkSender`,
  /// which the Recorder uses as its transport. Notes and their statuses arrive
  /// on the same user-info queue, and deletions, retries and questions about a
  /// Note go back on it. The answer to a question comes back the same way, its
  /// Evidence clips as files.
  public final class WatchChunkLink: NSObject, WCSessionDelegate, Sendable {
    public let sender: ChunkSender
    private let fileLocation: @Sendable (ChunkKey) -> URL
    private let summaryArrived: @Sendable (NoteSummary) -> Void
    private let replyArrived: @Sendable (QuestionReply) -> Void
    private let clips: EvidenceClipStore
    private let clipArrived: @Sendable (EvidenceClipMetadata) -> Void
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "WatchChunkLink")

    /// - Parameters:
    ///   - fileLocation: Where a Chunk's audio lives on the Watch, so a retry
    ///     after relaunch resends the Watch's own copy.
    ///   - acknowledge: Removes a Chunk the iPhone has stored.
    ///   - summaryArrived: Called with each Note, or Note status, the iPhone
    ///     sends.
    ///   - replyArrived: Called with each answer the iPhone sends.
    ///   - clips: Where Evidence clips are kept.
    ///   - clipArrived: Called once an Evidence clip is in `clips`.
    public init(
      fileLocation: @escaping @Sendable (ChunkKey) -> URL,
      acknowledge: @escaping @Sendable (ChunkKey) throws -> Void,
      summaryArrived: @escaping @Sendable (NoteSummary) -> Void,
      replyArrived: @escaping @Sendable (QuestionReply) -> Void,
      clips: EvidenceClipStore,
      clipArrived: @escaping @Sendable (EvidenceClipMetadata) -> Void
    ) {
      sender = ChunkSender(session: SessionFileTransfer(), acknowledge: acknowledge)
      self.fileLocation = fileLocation
      self.summaryArrived = summaryArrived
      self.replyArrived = replyArrived
      self.clips = clips
      self.clipArrived = clipArrived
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
      let receipts = ChunkKey.receipts(in: userInfo)
      if !receipts.isEmpty { sender.receiptsArrived(receipts) }
      if let summary = NoteSummary.summary(in: userInfo) {
        logger.info("Note \(summary.noteID, privacy: .public) arrived")
        summaryArrived(summary)
      }
      if let reply = QuestionReply.reply(in: userInfo) {
        logger.info("Answer \(reply.questionID, privacy: .public) arrived")
        replyArrived(reply)
      }
    }

    /// An Evidence clip for an answer. The system deletes the file once this
    /// returns, so it is moved into the store here.
    public func session(_ session: WCSession, didReceive file: WCSessionFile) {
      guard let clip = EvidenceClipMetadata(transferMetadata: file.metadata) else { return }
      do {
        try clips.store(file.fileURL, as: clip)
        clipArrived(clip)
      } catch {
        logger.error("Clip for answer \(clip.questionID, privacy: .public) not stored: \(error)")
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
