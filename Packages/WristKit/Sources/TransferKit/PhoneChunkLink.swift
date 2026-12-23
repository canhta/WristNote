import Foundation
import NoteKit
import os

/// The iPhone's one link from the Watch. Stores each Chunk that arrives in
/// the inbox before the delegate call returns (the system deletes the file
/// afterwards), receipts it, then hands it on; takes the Watch's requests to
/// delete, retry or deliver a Note, its questions about a Note and the
/// Wearer's etiquette Got it. It also tells the `WatchOutbox` when the session
/// activates, and removes each clip whose transfer ended.
///
/// On iOS it is the WCSession's delegate; elsewhere, tests drive the same
/// entry points.
public final class PhoneChunkLink: NSObject, Sendable {
  private let receiver: ChunkReceiver
  private let outbox: WatchOutbox
  private let received: @Sendable (Chunk) -> Void
  private let deletionRequested: @Sendable (UUID) -> Void
  private let retryRequested: @Sendable (UUID) -> Void
  private let deliveryRequested: @Sendable (DeliveryRequest) -> Void
  private let questionAsked: @Sendable (Question) -> Void
  private let etiquetteAcknowledged: @Sendable () -> Void
  private let watchReachChanged: @Sendable (Bool) -> Void
  private let logger = Logger(category: "PhoneChunkLink")

  /// - Parameters:
  ///   - receiver: Stores and receipts the Watch's Chunks.
  ///   - outbox: What the iPhone sends the Watch.
  ///   - received: Called with each newly stored Chunk; duplicates are
  ///     dropped.
  ///   - deletionRequested: Called with each Note the Wearer deleted on the
  ///     Watch.
  ///   - retryRequested: Called with each failed Note the Wearer asked to
  ///     retry on the Watch.
  ///   - deliveryRequested: Called with each delivery the Wearer asked for on
  ///     the Watch.
  ///   - questionAsked: Called with each question the Wearer asked about a
  ///     Note on the Watch.
  ///   - etiquetteAcknowledged: Called when the Wearer's Got it on the Watch
  ///     arrives.
  ///   - watchReachChanged: Called with whether the session reaches a Watch app:
  ///     after activation, and when a Watch app is installed or removed.
  public init(
    receiver: ChunkReceiver,
    outbox: WatchOutbox,
    received: @escaping @Sendable (Chunk) -> Void,
    deletionRequested: @escaping @Sendable (UUID) -> Void,
    retryRequested: @escaping @Sendable (UUID) -> Void,
    deliveryRequested: @escaping @Sendable (DeliveryRequest) -> Void,
    questionAsked: @escaping @Sendable (Question) -> Void,
    etiquetteAcknowledged: @escaping @Sendable () -> Void,
    watchReachChanged: @escaping @Sendable (Bool) -> Void
  ) {
    self.receiver = receiver
    self.outbox = outbox
    self.received = received
    self.deletionRequested = deletionRequested
    self.retryRequested = retryRequested
    self.deliveryRequested = deliveryRequested
    self.questionAsked = questionAsked
    self.etiquetteAcknowledged = etiquetteAcknowledged
    self.watchReachChanged = watchReachChanged
    super.init()
  }

  /// The session activated: what waited for it goes.
  public func sessionActivated() {
    outbox.sessionActivated()
    watchStateChanged()
  }

  /// A Watch was paired or its app installed, or the reverse.
  public func watchStateChanged() {
    watchReachChanged(outbox.reachesWatch)
  }

  /// A Chunk from the Watch. It is stored before this returns.
  public func receive(file: URL, metadata: [String: Any]?) {
    do {
      guard let chunk = try receiver.receive(file: file, metadata: metadata) else {
        if let key = try? ChunkMetadata(transferMetadata: metadata).key {
          logger.notice(
            "Chunk \(key.noteID, privacy: .public)/\(key.sequence) arrived again; receipted again")
        }
        return
      }
      logger.notice(
        "Received Chunk \(chunk.metadata.recording.noteID, privacy: .public)/\(chunk.metadata.sequence)"
      )
      received(chunk)
    } catch {
      logger.error("A received file was not stored: \(error)")
    }
  }

  /// A request from the Watch's user-info queue. Each dictionary holds one.
  public func receive(userInfo: [String: Any]) {
    if let noteID = WatchNote.deletion(in: userInfo) {
      logger.info("Watch deleted note \(noteID, privacy: .public)")
      deletionRequested(noteID)
    }
    if let noteID = WatchNote.retry(in: userInfo) {
      logger.info("Watch asked to retry note \(noteID, privacy: .public)")
      retryRequested(noteID)
    }
    if let request = DeliveryRequest(in: userInfo) {
      logger.info(
        "Watch asked for note \(request.noteID, privacy: .public) to go to \(request.destination.rawValue, privacy: .public)"
      )
      deliveryRequested(request)
    }
    if let question = Question(userInfo: userInfo) {
      logger.info(
        "Watch asked question \(question.questionID, privacy: .public) about note \(question.noteID, privacy: .public)"
      )
      questionAsked(question)
    }
    if EtiquetteAcknowledgement(userInfo: userInfo) != nil {
      logger.info("Watch acknowledged the etiquette")
      etiquetteAcknowledged()
    }
  }

  /// A clip reached the Watch, or failed to: either way the iPhone's copy is
  /// done with, since the Recording audio stays here.
  public func transferFinished(file: URL, metadata: [String: Any]?, error: (any Error)?) {
    let name: String
    if let clip = AnswerClipMetadata(transferMetadata: metadata) {
      name = "Clip \(clip.segmentID) of answer \(clip.questionID)"
    } else if let key = EvidenceClipKey(transferMetadata: metadata) {
      name = "Evidence clip \(key.item) of note \(key.noteID)"
    } else {
      return
    }
    if let error { logger.error("\(name, privacy: .public) not delivered: \(error)") }
    do {
      try FileManager.default.removeItem(at: file)
    } catch {
      logger.error("\(name, privacy: .public) not removed: \(error)")
    }
  }
}

#if os(iOS)
  import WatchConnectivity

  extension PhoneChunkLink: WCSessionDelegate {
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
      if let error {
        Logger(category: "PhoneChunkLink").error("Session activation failed: \(error)")
      }
      if activationState == .activated { sessionActivated() }
    }

    public func sessionWatchStateDidChange(_ session: WCSession) {
      watchStateChanged()
    }

    public func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The Wearer switched to another Watch: start a session with it.
    public func sessionDidDeactivate(_ session: WCSession) {
      session.activate()
    }

    public func session(_ session: WCSession, didReceive file: WCSessionFile) {
      receive(file: file.fileURL, metadata: file.metadata)
    }

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
      receive(userInfo: userInfo)
    }

    public func session(
      _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?
    ) {
      transferFinished(
        file: fileTransfer.file.fileURL, metadata: fileTransfer.file.metadata, error: error)
    }
  }

  /// Receipts back to the Watch over the default WCSession's user-info queue.
  public struct SessionReceiptChannel: ChunkReceiptChannel {
    public init() {}

    public func send(_ receipts: [ChunkKey]) {
      WCSession.default.transferUserInfo(ChunkKey.receiptUserInfo(for: receipts))
    }
  }
#endif
