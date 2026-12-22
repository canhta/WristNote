import Foundation
import NoteKit
import os

/// Where the Watch keeps a Recording's Chunks until the iPhone acknowledges
/// them.
public protocol ChunkFiles: Sendable {
  /// Where a Chunk's audio lives on the Watch, so a retry after relaunch
  /// resends the Watch's own copy.
  func fileURL(for key: ChunkKey) -> URL
  /// Removes a Chunk the iPhone has stored.
  func acknowledge(_ key: ChunkKey) throws
}

/// The Watch's one link to the iPhone, owned by the app root. Carries the
/// Watch's Chunks by file transfer and takes the iPhone's receipts from its
/// user-info queue; owns the `ChunkSender`, which the Recorder uses as its
/// transport. Notes, their statuses, delivery results and Evidence clips go
/// to `WatchNotes`; the Wearer's Double Tap settings, record prompts,
/// Template names and answers to questions go to the closures given. A link
/// without Chunk storage still carries everything else.
///
/// On watchOS it is the WCSession's delegate; elsewhere, tests drive the
/// same entry points.
public final class WatchChunkLink: NSObject, Sendable {
  public let sender: ChunkSender
  private let chunks: (any ChunkFiles)?
  private let requests: UserInfoOutbox
  private let inbox: WatchInbox
  private let notes: WatchNotes
  private let answerClips: ClipStore
  private let answerClipArrived: @Sendable (AnswerClipMetadata) -> Void
  private let logger = Logger(category: "WatchChunkLink")

  /// - Parameters:
  ///   - files: The session that transfers Chunk files.
  ///   - chunks: The Watch's Chunk storage; nil when it could not be opened.
  ///   - requests: The Wearer's requests and questions to the iPhone.
  ///   - notes: Receives Notes, delivery results and Evidence clips.
  ///   - answerClips: Where the clips of an answer's Evidence are kept.
  public init(
    files: any FileTransferSession,
    chunks: (any ChunkFiles)?,
    requests: UserInfoOutbox,
    notes: WatchNotes,
    answerClips: ClipStore,
    settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void,
    promptArrived: @escaping @Sendable (RecordPrompt) -> Void,
    templateNamesArrived: @escaping @Sendable (WatchTemplateNames) -> Void,
    etiquetteAcknowledged: @escaping @Sendable () -> Void,
    replyArrived: @escaping @Sendable (QuestionReply) -> Void,
    answerClipArrived: @escaping @Sendable (AnswerClipMetadata) -> Void
  ) {
    let sender = ChunkSender(session: files) { try chunks?.acknowledge($0) }
    self.sender = sender
    self.chunks = chunks
    self.requests = requests
    self.notes = notes
    self.answerClips = answerClips
    self.answerClipArrived = answerClipArrived
    let evidence = notes.evidence
    let logger = logger
    inbox = WatchInbox(
      receiptsArrived: { sender.receiptsArrived($0) },
      noteArrived: { note in Task { @MainActor in notes.received(note) } },
      noteDeleted: { noteID in Task { @MainActor in notes.deletedOnPhone(noteID) } },
      settingsArrived: settingsArrived,
      replyArrived: replyArrived,
      evidenceExpired: { noteID in
        do {
          try evidence.expire(folder: noteID)
          logger.info("Evidence of note \(noteID, privacy: .public) expired")
        } catch {
          logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
        }
        Task { @MainActor in notes.evidenceChanged() }
      },
      promptArrived: promptArrived,
      deliveryArrived: { result in Task { @MainActor in notes.deliveryArrived(result) } },
      templateNamesArrived: templateNamesArrived,
      etiquetteAcknowledged: etiquetteAcknowledged
    )
    super.init()
  }

  /// The session is activated: requests that waited go, the latest
  /// application context is read, and Chunks waiting for the session are
  /// sent. `outstanding` are the metadata of transfers the session still
  /// holds from before the app relaunched.
  public func sessionActivated(
    applicationContext: [String: Any], outstanding: [[String: Any]?]
  ) {
    requests.sessionActivated()
    inbox.receive(applicationContext: applicationContext)
    sender.sessionActivated(outstanding: outstanding.compactMap(chunk(in:)))
  }

  /// A Chunk's file transfer ended.
  public func transferFinished(metadata: [String: Any]?, error: (any Error)?) {
    guard let chunk = chunk(in: metadata) else {
      logger.error("A finished transfer carried no Chunk metadata")
      return
    }
    sender.transferFinished(chunk, error: error)
  }

  public func receive(userInfo: [String: Any]) {
    inbox.receive(userInfo)
  }

  public func receive(applicationContext: [String: Any]) {
    inbox.receive(applicationContext: applicationContext)
  }

  /// A clip from the iPhone: of an Item's Evidence, or of an answer's. It
  /// is moved into its store before this returns, because the system
  /// deletes the file afterwards.
  public func receive(file: URL, metadata: [String: Any]?) {
    if let clip = AnswerClipMetadata(transferMetadata: metadata) {
      do {
        try answerClips.save(moving: file, as: clip)
        answerClipArrived(clip)
      } catch {
        logger.error("Clip for answer \(clip.questionID, privacy: .public) not stored: \(error)")
      }
      return
    }
    guard let key = EvidenceClipKey(transferMetadata: metadata) else {
      logger.error("A received file was not an Evidence clip")
      return
    }
    do {
      try notes.evidence.save(moving: file, as: key)
      Task { @MainActor [notes] in notes.evidenceChanged() }
    } catch {
      logger.error(
        "Evidence clip \(key.item) of note \(key.noteID, privacy: .public) not kept: \(error)")
    }
  }

  /// Sends a question about a Note to the iPhone. It waits in the user-info
  /// queue until the iPhone is in range. False when the session is not active.
  public func sendQuestion(_ question: Question) -> Bool {
    guard requests.sendIfActivated(question.userInfo) else {
      logger.error("Question \(question.questionID, privacy: .public) not sent: session inactive")
      return false
    }
    return true
  }

  /// The iPhone is reachable again.
  public func counterpartBecameReachable() {
    sender.counterpartBecameReachable()
  }

  private func chunk(in metadata: [String: Any]?) -> Chunk? {
    guard let metadata, let chunks,
      let chunk = try? ChunkMetadata(transferMetadata: metadata)
    else { return nil }
    return Chunk(metadata: chunk, file: chunks.fileURL(for: chunk.key))
  }
}

#if os(watchOS)
  import WatchConnectivity

  extension WatchChunkLink: WCSessionDelegate {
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
        Logger(category: "WatchChunkLink").error(
          "Session not activated: \(String(describing: error))")
        return
      }
      sessionActivated(
        applicationContext: session.receivedApplicationContext,
        outstanding: session.outstandingFileTransfers.map(\.file.metadata))
    }

    public func session(
      _ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?
    ) {
      transferFinished(metadata: fileTransfer.file.metadata, error: error)
    }

    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
      receive(userInfo: userInfo)
    }

    public func session(
      _ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]
    ) {
      receive(applicationContext: applicationContext)
    }

    public func session(_ session: WCSession, didReceive file: WCSessionFile) {
      receive(file: file.fileURL, metadata: file.metadata)
    }

    public func sessionReachabilityDidChange(_ session: WCSession) {
      if session.isReachable { counterpartBecameReachable() }
    }
  }

  /// `FileTransferSession` over the default WCSession.
  public struct SessionFileTransfer: FileTransferSession {
    public init() {}

    public func transferFile(_ chunk: Chunk) {
      WCSession.default.transferFile(chunk.file, metadata: chunk.metadata.transferMetadata)
    }
  }
#endif
