#if os(iOS)
  import DestinationKit
  import Foundation
  import NoteKit
  import TransferKit
  import UserNotifications
  import WatchConnectivity
  import os

  /// `WatchDelivery` over the default WCSession: a ready Note travels to the
  /// Watch by `transferUserInfo`, each Item's Evidence clip by `transferFile`
  /// (the Watch holds no Recording audio), and a local notification on the
  /// iPhone mirrors to the Watch when the iPhone is locked. Statuses go by
  /// `transferUserInfo` alone, and a newer one cancels the older statuses of
  /// the same Note still waiting for the Watch.
  public struct SessionWatchDelivery: WatchDelivery {
    private let logger = Logger(category: "WatchDelivery")

    public init() {}

    public func send(_ note: Delivery) async {
      guard
        send(
          WatchNote(
            noteID: note.noteID,
            recordedAt: note.recordedAt,
            title: note.title,
            oneLiner: note.oneLiner,
            mode: note.mode,
            isPartial: note.isPartial,
            items: note.items
          ))
      else { return }
      sendEvidenceClips(of: note, over: WCSession.default)
      await notify(note)
    }

    public func report(_ status: WatchNote) {
      send(status)
    }

    public func report(_ result: DeliveryResult) {
      guard hasWatchApp(for: result.noteID) else { return }
      WCSession.default.transferUserInfo(result.userInfo)
    }

    /// Queues a Note, or a Note's status, for the Watch; false when there is
    /// no Watch app to send to.
    @discardableResult
    private func send(_ note: WatchNote) -> Bool {
      guard hasWatchApp(for: note.noteID) else { return false }
      WatchNoteQueue(session: DefaultWatchNoteSession()).send(note)
      return true
    }

    private func hasWatchApp(for noteID: UUID) -> Bool {
      let session = WCSession.default
      guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
        session.isWatchAppInstalled
      else {
        logger.error("Note \(noteID, privacy: .public) not sent: no Watch app to send to")
        return false
      }
      return true
    }

    /// Cuts each Item's Evidence from the Recording and sends it. A clip that
    /// cannot be cut is skipped: the Item still shows, without replay.
    private func sendEvidenceClips(of note: Delivery, over session: WCSession) {
      guard let evidence = note.evidence else { return }
      for (item, replay) in evidence.replays.sorted(by: { $0.key < $1.key }) {
        let key = EvidenceClipKey(noteID: note.noteID, item: item)
        let clip = Self.outgoingClips.appending(path: "\(note.noteID.uuidString)-\(item).m4a")
        do {
          try replay.writeClip(from: evidence.audio, to: clip)
          try StoragePolicy.protect(clip)
          session.transferFile(clip, metadata: key.transferMetadata)
        } catch {
          logger.error(
            "Evidence clip \(item) of note \(note.noteID, privacy: .public) not sent: \(error)")
        }
      }
    }

    /// Where clips wait until their transfer finishes; `PhoneChunkLink`
    /// deletes each one then.
    static let outgoingClips = FileManager.default.temporaryDirectory
      .appending(path: "EvidenceClips", directoryHint: .isDirectory)

    private func notify(_ note: Delivery) async {
      let content = UNMutableNotificationContent()
      content.title = note.title.isEmpty ? "Note ready" : note.title
      content.body = note.oneLiner
      content.sound = .default
      content.threadIdentifier = "notes"
      content.categoryIdentifier = NoteReadyNotification.categoryIdentifier
      content.userInfo = ["noteID": note.noteID.uuidString]
      let request = UNNotificationRequest(
        identifier: note.noteID.uuidString, content: content, trigger: nil)
      do {
        try await UNUserNotificationCenter.current().add(request)
      } catch {
        logger.error("Note \(note.noteID, privacy: .public) notification failed: \(error)")
      }
    }
  }
#endif
