#if os(iOS)
  import Foundation
  import NoteKit
  import TransferKit
  import UserNotifications
  import WatchConnectivity
  import os

  /// The Destination every ready Note goes to: its summary travels to the
  /// Watch by `transferUserInfo`, each Item's Evidence clip by `transferFile`
  /// (the Watch holds no Recording audio), and a local notification on the
  /// iPhone mirrors to the Watch when the iPhone is locked.
  public struct WatchDestination: Destination {
    public let id = DestinationID.watch
    public let title = "Apple Watch"
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "WatchDestination")

    public init() {}

    public func deliver(_ delivery: Delivery) async -> DeliveryStatus {
      let sent = sendSummary(of: delivery)
      let notified = await notify(delivery)
      return sent && notified ? .delivered : .failed
    }

    private func sendSummary(of delivery: Delivery) -> Bool {
      let sent = Self.send(
        NoteSummary(
          noteID: delivery.noteID,
          recordedAt: delivery.recordedAt,
          title: delivery.title,
          oneLiner: delivery.oneLiner,
          mode: delivery.mode,
          isPartial: delivery.isPartial,
          items: delivery.items
        ))
      if sent { sendEvidenceClips(of: delivery, over: WCSession.default) }
      return sent
    }

    /// Queues a Note, or a Note's status, for the Watch with
    /// `transferUserInfo`; false when there is no Watch app to send to.
    @discardableResult
    public static func send(_ summary: NoteSummary) -> Bool {
      let session = WCSession.default
      guard WCSession.isSupported(), session.activationState == .activated, session.isPaired,
        session.isWatchAppInstalled
      else {
        Logger(subsystem: "com.canhta.wristnote", category: "WatchDestination").error(
          "Note \(summary.noteID, privacy: .public) not sent: no Watch app to send to")
        return false
      }
      session.transferUserInfo(summary.userInfo)
      return true
    }

    /// Cuts each Item's Evidence from the Recording and sends it. A clip that
    /// cannot be cut is skipped: the Item still shows, without replay.
    private func sendEvidenceClips(of delivery: Delivery, over session: WCSession) {
      guard let evidence = delivery.evidence else { return }
      for (item, replay) in evidence.replays.sorted(by: { $0.key < $1.key }) {
        let key = EvidenceClipKey(noteID: delivery.noteID, item: item)
        let clip = Self.outgoingClips.appending(
          path: "\(delivery.noteID.uuidString)-\(item).m4a")
        do {
          try replay.writeClip(from: evidence.audio, to: clip)
          try StoragePolicy.protect(clip)
          session.transferFile(clip, metadata: key.transferMetadata)
        } catch {
          logger.error(
            "Evidence clip \(item) of note \(delivery.noteID, privacy: .public) not sent: \(error)")
        }
      }
    }

    /// Where clips wait until their transfer finishes; `PhoneChunkLink`
    /// deletes each one then.
    static let outgoingClips = FileManager.default.temporaryDirectory
      .appending(path: "EvidenceClips", directoryHint: .isDirectory)

    private func notify(_ delivery: Delivery) async -> Bool {
      let content = UNMutableNotificationContent()
      content.title = delivery.title.isEmpty ? "Note ready" : delivery.title
      content.body = delivery.oneLiner
      content.sound = .default
      content.threadIdentifier = "notes"
      content.categoryIdentifier = NoteReadyNotification.categoryIdentifier
      content.userInfo = ["noteID": delivery.noteID.uuidString]
      let request = UNNotificationRequest(
        identifier: delivery.noteID.uuidString, content: content, trigger: nil)
      do {
        try await UNUserNotificationCenter.current().add(request)
        return true
      } catch {
        logger.error("Note \(delivery.noteID, privacy: .public) notification failed: \(error)")
        return false
      }
    }
  }
#endif
