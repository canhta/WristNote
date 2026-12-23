import Foundation
import NoteKit
import Synchronization
import os

/// Everything the iPhone sends the Watch besides Chunk receipts, and the one
/// place that decides whether it can go.
///
/// Notes, their statuses, delivery results, deletions, expired Evidence,
/// answers and clips go to the session at once while it reaches a Watch app.
/// Before the session activates, and while it is inactive, they wait, across
/// relaunches, and go in order once it activates, before anything newer. They
/// are dropped only when there is no Watch app. A record prompt, the etiquette acknowledgement and
/// the Template names go now or not at all: the first is worth nothing
/// later, and the other two are sent again when a Watch app can be reached.
///
/// Only the newest message about a Note matters to a Watch that was away, so
/// a message takes back the older ones it makes pointless (`supersedes`),
/// whether they wait here or in the session.
///
/// What waits can hold a Note's content, so it is kept in a protected folder
/// (ADR-0006), never in the app's defaults.
public final class WatchOutbox: Sendable {
  /// Something waiting for the session to activate.
  private enum Waiting {
    case message([String: Any])
    /// A clip in the outbox's own folder, by its file name.
    case clip(String, metadata: [String: Any])

    init?(propertyList: [String: Any]) {
      if let userInfo = propertyList["message"] as? [String: Any] {
        self = .message(userInfo)
      } else if let name = propertyList["clip"] as? String,
        let metadata = propertyList["metadata"] as? [String: Any]
      {
        self = .clip(name, metadata: metadata)
      } else {
        return nil
      }
    }

    var propertyList: [String: Any] {
      switch self {
      case .message(let userInfo): ["message": userInfo]
      case .clip(let name, let metadata): ["clip": name, "metadata": metadata]
      }
    }
  }

  private let session: any WatchSession
  private let directory: URL
  private let lock = Mutex(())
  private let logger = Logger(category: "WatchOutbox")

  /// - Parameter directory: Where what waits is kept. The outbox creates it,
  ///   protected, when something first has to wait.
  public init(session: any WatchSession, directory: URL) {
    self.session = session
    self.directory = directory
  }

  /// Whether the session reaches a Watch app now.
  public var reachesWatch: Bool { session.reach == .watchApp }

  // MARK: - Kept until the session activates

  /// Sends a Note, or a Note's status. A ready Note stays until delivered;
  /// only statuses are superseded. False when there is no Watch app, so its
  /// Evidence clips need not be cut.
  @discardableResult public func send(_ note: WatchNote) -> Bool {
    send(note.userInfo, "Note \(note.noteID)")
  }

  /// Sends the result of a delivery the Wearer asked for on the Watch.
  public func send(_ result: DeliveryResult) {
    send(result.userInfo, "Delivery result of note \(result.noteID)")
  }

  /// Sends the news that a Note was deleted on the iPhone.
  public func sendDeletion(of noteID: UUID) {
    send(WatchNote.deletionUserInfo(noteID: noteID), "Deletion of note \(noteID)")
  }

  /// Tells the Watch a Note's Recording audio is gone, so it deletes that
  /// Note's Evidence clips.
  public func sendEvidenceExpiry(of noteID: UUID) {
    send(EvidenceClipKey.expiryUserInfo(noteID: noteID), "Evidence expiry of note \(noteID)")
  }

  public func send(_ settings: DoubleTapSettings) {
    send(settings.userInfo, "Double Tap settings")
  }

  /// Sends the reply to a question and the clips of the Evidence it cites,
  /// by Segment. False when there is no Watch app.
  public func send(_ reply: QuestionReply, clips: [Int: URL]) -> Bool {
    let isSent = send(reply.userInfo, "Answer \(reply.questionID)")
    for (segmentID, file) in clips.sorted(by: { $0.key < $1.key }) {
      let clip = AnswerClipMetadata(questionID: reply.questionID, segmentID: segmentID)
      send(clip: file, metadata: clip.transferMetadata)
    }
    return isSent
  }

  /// Sends the clip that replays an Item's Evidence. The outbox owns the file
  /// from here on: it is removed once its transfer ends
  /// (`PhoneChunkLink.transferFinished`), or now when it cannot go.
  public func send(clip file: URL, as key: EvidenceClipKey) {
    send(clip: file, metadata: key.transferMetadata)
  }

  // MARK: - Now or not at all

  /// Asks the Watch to offer a Recording. False when it was not sent: a
  /// prompt is about an event at hand, so it never waits.
  public func send(_ prompt: RecordPrompt) -> Bool {
    sendNow(prompt.userInfo)
  }

  /// Sends the etiquette acknowledgement once the Wearer has given it on
  /// this iPhone, and once only: when they give it, or, while no Watch app
  /// could take it then, when the session can first reach one. Nothing goes
  /// when the acknowledgement came from the Watch.
  public func sendEtiquetteAcknowledgement(from defaults: UserDefaults = .standard) {
    guard RecordingNotice.isEtiquetteAcknowledged(in: defaults),
      !defaults.bool(forKey: EtiquetteAcknowledgement.sharedKey)
    else { return }
    if sendNow(EtiquetteAcknowledgement().userInfo) {
      defaults.set(true, forKey: EtiquetteAcknowledgement.sharedKey)
    }
  }

  /// Replaces the Template names the Watch shows; it reads the latest when
  /// it launches. `WatchTemplateNamesPublisher` sends them again when a Watch
  /// app can be reached.
  public func send(_ names: WatchTemplateNames) {
    guard reachesWatch else { return }
    do {
      try session.updateApplicationContext(names.userInfo)
    } catch {
      logger.error("The Watch's Template names were not sent: \(error)")
    }
  }

  // MARK: - Sending

  /// The session activated: what waited goes, in order, or is dropped when
  /// there is no Watch app.
  public func sessionActivated() {
    lock.withLock { _ in
      switch session.reach {
      case .notActivated:
        return
      case .watchApp:
        transferWaiting()
      case .noWatchApp:
        let waiting = waiting()
        guard !waiting.isEmpty else { return }
        logger.error("\(waiting.count) messages dropped: no Watch app to send to")
        do {
          try FileManager.default.removeItem(at: directory)
        } catch {
          logger.error("Messages for the Watch not removed: \(error)")
        }
      }
    }
  }

  /// Hands what waited to the session, in order, less what `newer` makes
  /// pointless. Called with the lock held. The session activates before
  /// `sessionActivated` is called, so every send does this first: what waits
  /// is older.
  private func transferWaiting(before newer: [String: Any] = [:]) {
    let waiting = waiting()
    guard !waiting.isEmpty else { return }
    for item in waiting where !isSuperseded(item, by: newer) {
      switch item {
      case .message(let userInfo): transfer(userInfo)
      case .clip(let name, let metadata):
        let file = directory.appending(path: name)
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
          logger.error("A clip that waited for the Watch is gone")
          continue
        }
        session.transferFile(file, metadata: metadata)
      }
    }
    keep([])
  }

  /// Sends or keeps a message; false when there is no Watch app. `name` is
  /// for the log: IDs only.
  @discardableResult private func send(_ userInfo: [String: Any], _ name: String) -> Bool {
    lock.withLock { _ in
      switch session.reach {
      case .watchApp:
        transferWaiting(before: userInfo)
        transfer(userInfo)
      case .notActivated:
        keep(waiting().filter { !isSuperseded($0, by: userInfo) } + [.message(userInfo)])
      case .noWatchApp:
        logger.error("\(name, privacy: .public) not sent: no Watch app to send to")
        return false
      }
      return true
    }
  }

  private func sendNow(_ userInfo: [String: Any]) -> Bool {
    lock.withLock { _ in
      guard session.reach == .watchApp else { return false }
      transfer(userInfo)
      return true
    }
  }

  private func transfer(_ userInfo: [String: Any]) {
    session.cancelOutstanding { Self.supersedes(userInfo, $0) }
    session.transferUserInfo(userInfo)
  }

  private func send(clip file: URL, metadata: [String: Any]) {
    lock.withLock { _ in
      do {
        switch session.reach {
        case .watchApp:
          transferWaiting()
          session.transferFile(file, metadata: metadata)
        case .notActivated:
          // Into the outbox's folder: the system may empty the temporary one
          // before the session activates.
          let name = "\(UUID().uuidString).m4a"
          try StoragePolicy.createProtectedDirectory(at: directory)
          let kept = directory.appending(path: name)
          try FileManager.default.moveItem(at: file, to: kept)
          try StoragePolicy.protect(kept)
          keep(waiting() + [.clip(name, metadata: metadata)])
        case .noWatchApp:
          try FileManager.default.removeItem(at: file)
        }
      } catch {
        logger.error("A clip for the Watch was not kept or removed: \(error)")
      }
    }
  }

  // MARK: - What a message makes pointless

  /// Whether `new` leaves `old`, not delivered yet, with nothing to say:
  /// a Note or status replaces that Note's earlier statuses, a deletion
  /// everything about its Note, and a delivery result or the settings the
  /// ones before.
  private static func supersedes(_ new: [String: Any], _ old: [String: Any]) -> Bool {
    if let note = WatchNote(userInfo: new) {
      guard let earlier = WatchNote(userInfo: old) else { return false }
      return earlier.noteID == note.noteID && earlier.status != .ready
    }
    if let noteID = WatchNote.deletion(in: new) {
      return WatchNote(userInfo: old)?.noteID == noteID
        || DeliveryResult(userInfo: old)?.noteID == noteID
    }
    if let result = DeliveryResult(userInfo: new) {
      guard let earlier = DeliveryResult(userInfo: old) else { return false }
      return earlier.noteID == result.noteID && earlier.destination == result.destination
    }
    if DoubleTapSettings(userInfo: new) != nil {
      return DoubleTapSettings(userInfo: old) != nil
    }
    return false
  }

  /// Whether `new` leaves something waiting here pointless. The Evidence
  /// clips of a Note that is deleted, or whose audio is gone, go too, and
  /// their files with them.
  private func isSuperseded(_ item: Waiting, by new: [String: Any]) -> Bool {
    switch item {
    case .message(let old):
      return Self.supersedes(new, old)
    case .clip(let name, let metadata):
      guard let noteID = WatchNote.deletion(in: new) ?? EvidenceClipKey.expiry(in: new),
        EvidenceClipKey(transferMetadata: metadata)?.noteID == noteID
      else { return false }
      do {
        try FileManager.default.removeItem(at: directory.appending(path: name))
      } catch {
        logger.error("A clip of note \(noteID, privacy: .public) was not removed: \(error)")
      }
      return true
    }
  }

  // MARK: - What waits

  private var file: URL { directory.appending(path: "Waiting.plist") }

  private func waiting() -> [Waiting] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      return []
    }
    do {
      let list = try PropertyListSerialization.propertyList(
        from: Data(contentsOf: file), format: nil)
      return (list as? [[String: Any]] ?? []).compactMap(Waiting.init(propertyList:))
    } catch {
      logger.error("Messages waiting for the Watch are unreadable: \(error)")
      return []
    }
  }

  private func keep(_ waiting: [Waiting]) {
    do {
      if waiting.isEmpty {
        try FileManager.default.removeItem(at: file)
        return
      }
      try StoragePolicy.createProtectedDirectory(at: directory)
      let data = try PropertyListSerialization.data(
        fromPropertyList: waiting.map(\.propertyList), format: .binary, options: 0)
      try data.write(to: file, options: .atomic)
      try StoragePolicy.protect(file)
    } catch {
      logger.error("Messages waiting for the Watch not kept: \(error)")
    }
  }
}

#if os(iOS)
  extension WatchOutbox {
    /// The outbox of this iPhone's one WCSession.
    public static let `default` = WatchOutbox(
      session: DefaultWatchSession(),
      directory: URL.applicationSupportDirectory.appending(
        path: "WatchOutbox", directoryHint: .isDirectory))
  }
#endif
