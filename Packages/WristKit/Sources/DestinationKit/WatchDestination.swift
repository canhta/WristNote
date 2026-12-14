#if os(iOS)
  import Foundation
  import NoteKit
  import TransferKit
  import UserNotifications
  import WatchConnectivity
  import os

  /// The Destination every ready Note goes to: its summary travels to the
  /// Watch by `transferUserInfo`, and a local notification on the iPhone
  /// mirrors to the Watch when the iPhone is locked.
  public struct WatchDestination: Destination {
    public let id = DestinationID("watch")
    private let logger = Logger(subsystem: "com.canhta.wristnote", category: "WatchDestination")

    public init() {}

    public func deliver(_ delivery: Delivery) async -> DeliveryStatus {
      let sent = sendSummary(of: delivery)
      let notified = await notify(delivery)
      return sent && notified ? .delivered : .failed
    }

    private func sendSummary(of delivery: Delivery) -> Bool {
      Self.send(
        NoteSummary(
          noteID: delivery.noteID,
          recordedAt: delivery.recordedAt,
          title: delivery.title,
          oneLiner: delivery.oneLiner,
          mode: delivery.mode,
          isPartial: delivery.isPartial,
          items: delivery.items
        ))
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
