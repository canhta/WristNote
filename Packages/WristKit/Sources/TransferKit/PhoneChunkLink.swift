#if os(iOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Receives the Watch's Chunks over WCSession file transfer. Each file is
  /// stored in the inbox before the delegate call returns (the system deletes
  /// it afterwards), receipted to the Watch by `transferUserInfo`, then handed
  /// on. Takes the Watch's requests to delete or retry a Note, and its
  /// questions about a Note, from the same user-info queue.
  public final class PhoneChunkLink: NSObject, WCSessionDelegate, Sendable {
    private let receiver: ChunkReceiver
    private let received: @Sendable (Chunk) -> Void
    private let deletionRequested: @Sendable (UUID) -> Void
    private let retryRequested: @Sendable (UUID) -> Void
    private let questionAsked: @Sendable (Question) -> Void
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "PhoneChunkLink")

    /// - Parameter received: Called with each newly stored Chunk; duplicates
    ///   are dropped.
    /// - Parameter deletionRequested: Called with each Note the Wearer deleted
    ///   on the Watch.
    /// - Parameter retryRequested: Called with each failed Note the Wearer
    ///   asked to retry on the Watch.
    /// - Parameter questionAsked: Called with each question the Wearer asked
    ///   about a Note on the Watch.
    public init(
      inbox: ChunkInbox,
      received: @escaping @Sendable (Chunk) -> Void,
      deletionRequested: @escaping @Sendable (UUID) -> Void,
      retryRequested: @escaping @Sendable (UUID) -> Void,
      questionAsked: @escaping @Sendable (Question) -> Void
    ) {
      receiver = ChunkReceiver(inbox: inbox, receipts: SessionReceiptChannel())
      self.received = received
      self.deletionRequested = deletionRequested
      self.retryRequested = retryRequested
      self.questionAsked = questionAsked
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
      if let question = Question.question(in: userInfo) {
        logger.info(
          "Watch asked question \(question.questionID, privacy: .public) about note \(question.noteID, privacy: .public)"
        )
        questionAsked(question)
      }
    }

    /// An Evidence clip the Watch has received is no longer needed here.
    public func session(
      _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?
    ) {
      guard EvidenceClipMetadata(transferMetadata: fileTransfer.file.metadata) != nil else {
        return
      }
      try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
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
