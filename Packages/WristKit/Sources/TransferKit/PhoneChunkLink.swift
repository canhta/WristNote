#if os(iOS)
  import Foundation
  import NoteKit
  import WatchConnectivity
  import os

  /// Receives the Watch's Chunks over WCSession file transfer. Each file is
  /// stored in the inbox before the delegate call returns (the system deletes
  /// it afterwards), receipted to the Watch by `transferUserInfo`, then handed
  /// on. Takes the Watch's requests to delete, retry or deliver a Note, its
  /// questions about a Note and the Wearer's etiquette Got it from the same
  /// user-info queue.
  public final class PhoneChunkLink: NSObject, WCSessionDelegate, Sendable {
    private let receiver: ChunkReceiver
    private let received: @Sendable (Chunk) -> Void
    private let deletionRequested: @Sendable (UUID) -> Void
    private let sessionReady: @Sendable () -> Void
    private let retryRequested: @Sendable (UUID) -> Void
    private let deliveryRequested: @Sendable (DeliveryRequest) -> Void
    private let questionAsked: @Sendable (Question) -> Void
    private let etiquetteAcknowledged: @Sendable () -> Void
    private let logger = Logger(category: "PhoneChunkLink")

    /// - Parameter received: Called with each newly stored Chunk; duplicates
    ///   are dropped.
    /// - Parameter deletionRequested: Called with each Note the Wearer deleted
    ///   on the Watch.
    /// - Parameter retryRequested: Called with each failed Note the Wearer
    ///   asked to retry on the Watch.
    /// - Parameter deliveryRequested: Called with each delivery the Wearer
    ///   asked for on the Watch.
    /// - Parameter questionAsked: Called with each question the Wearer asked
    ///   about a Note on the Watch.
    /// - Parameter etiquetteAcknowledged: Called when the Wearer's Got it on
    ///   the Watch arrives.
    /// - Parameter sessionReady: Called whenever the session can reach a
    ///   Watch app: after activation, and when a Watch app is installed.
    public init(
      inbox: ChunkInbox,
      received: @escaping @Sendable (Chunk) -> Void,
      deletionRequested: @escaping @Sendable (UUID) -> Void,
      retryRequested: @escaping @Sendable (UUID) -> Void,
      deliveryRequested: @escaping @Sendable (DeliveryRequest) -> Void,
      questionAsked: @escaping @Sendable (Question) -> Void,
      etiquetteAcknowledged: @escaping @Sendable () -> Void,
      sessionReady: @escaping @Sendable () -> Void
    ) {
      receiver = ChunkReceiver(inbox: inbox, receipts: SessionReceiptChannel())
      self.received = received
      self.deletionRequested = deletionRequested
      self.sessionReady = sessionReady
      self.retryRequested = retryRequested
      self.deliveryRequested = deliveryRequested
      self.questionAsked = questionAsked
      self.etiquetteAcknowledged = etiquetteAcknowledged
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
        else {
          if let key = try? ChunkMetadata(transferMetadata: file.metadata).key {
            logger.notice(
              "Chunk \(key.noteID, privacy: .public)/\(key.sequence) arrived again; receipted again"
            )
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

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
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

    /// An Evidence clip reached the Watch, or failed to: either way the
    /// iPhone's copy is done with, since the Recording audio stays here.
    public func session(
      _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?
    ) {
      if let clip = AnswerClipMetadata(transferMetadata: fileTransfer.file.metadata) {
        do {
          try FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        } catch {
          logger.error(
            "Clip \(clip.segmentID) of answer \(clip.questionID, privacy: .public) not removed: \(error)"
          )
        }
        return
      }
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
    /// Note's Evidence clips. The message waits for the session to activate,
    /// then in the user-info queue until delivered.
    public static func sendEvidenceExpiry(noteID: UUID) {
      expiries.send(EvidenceClipKey.expiryUserInfo(noteID: noteID))
    }

    private static let expiries = UserInfoOutbox(
      session: DefaultUserInfoSession(), key: "pendingEvidenceExpiries")

    public func session(
      _ session: WCSession,
      activationDidCompleteWith activationState: WCSessionActivationState,
      error: (any Error)?
    ) {
      if let error { logger.error("Session activation failed: \(error)") }
      if activationState == .activated {
        Self.expiries.sessionActivated()
        sessionReady()
      }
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

    @discardableResult public func send(_ userInfo: [String: Any]) -> Bool {
      let session = WCSession.default
      guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
        session.isWatchAppInstalled
      else { return false }
      session.transferUserInfo(userInfo)
      return true
    }
  }

  /// The Template names for the Watch, as the default WCSession's application
  /// context: the latest replaces the last, and the Watch reads it on launch.
  /// Sends nothing while there is no Watch app to receive it.
  public struct SessionApplicationContextChannel: ApplicationContextChannel {
    private static let logger = Logger(category: "SessionApplicationContextChannel")

    public init() {}

    public func update(_ context: [String: Any]) {
      let session = WCSession.default
      guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
        session.isWatchAppInstalled
      else { return }
      do {
        try session.updateApplicationContext(context)
      } catch {
        Self.logger.error("The Watch's Template names were not sent: \(error)")
      }
    }
  }

  /// Receipts back to the Watch over the default WCSession's user-info queue.
  private struct SessionReceiptChannel: ChunkReceiptChannel {
    func send(_ receipts: [ChunkKey]) {
      WCSession.default.transferUserInfo(ChunkKey.receiptUserInfo(for: receipts))
    }
  }
#endif
