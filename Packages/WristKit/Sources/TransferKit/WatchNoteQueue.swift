import Foundation
import NoteKit

/// The iPhone's side of a WCSession's user-info queue, or a stand-in for it
/// in tests.
public protocol WatchNoteSession: Sendable {
  func transferUserInfo(_ userInfo: [String: Any])
  /// Cancels every transfer that has not reached the Watch yet and whose
  /// dictionary the closure accepts.
  func cancelOutstanding(where isSuperseded: ([String: Any]) -> Bool)
}

/// Notes, their statuses and the results of deliveries the Wearer asked for,
/// on their way to the Watch: the one way the iPhone sends them. While the
/// Watch is out of range, each status would queue behind the last, and the
/// Watch would replay them all on return. Only the newest message about a
/// Note matters then, so sending one cancels the statuses of that Note still
/// waiting, and a delivery result cancels the older ones for the same Note
/// and Destination.
public struct WatchNoteQueue: Sendable {
  private let session: any WatchNoteSession

  public init(session: any WatchNoteSession) {
    self.session = session
  }

  /// Queues a Note, or a Note's status, for the Watch. A ready Note stays in
  /// the queue until delivered; only statuses are superseded.
  public func send(_ note: WatchNote) {
    session.cancelOutstanding { userInfo in
      guard let waiting = WatchNote(userInfo: userInfo) else { return false }
      return waiting.noteID == note.noteID && waiting.status != .ready
    }
    session.transferUserInfo(note.userInfo)
  }

  /// Queues the news that a Note was deleted on the iPhone. Nothing still
  /// waiting about that Note matters any more, so it is cancelled.
  public func sendDeletion(of noteID: UUID) {
    session.cancelOutstanding { userInfo in
      WatchNote(userInfo: userInfo)?.noteID == noteID
        || DeliveryResult(userInfo: userInfo)?.noteID == noteID
    }
    session.transferUserInfo(WatchNote.deletionUserInfo(noteID: noteID))
  }

  /// Queues the result of a delivery the Wearer asked for on the Watch.
  public func send(_ result: DeliveryResult) {
    session.cancelOutstanding { userInfo in
      guard let waiting = DeliveryResult(userInfo: userInfo) else { return false }
      return waiting.noteID == result.noteID && waiting.destination == result.destination
    }
    session.transferUserInfo(result.userInfo)
  }
}

#if os(iOS)
  import WatchConnectivity

  /// `WatchNoteSession` over the default WCSession.
  public struct DefaultWatchNoteSession: WatchNoteSession {
    public init() {}

    public func transferUserInfo(_ userInfo: [String: Any]) {
      WCSession.default.transferUserInfo(userInfo)
    }

    public func cancelOutstanding(where isSuperseded: ([String: Any]) -> Bool) {
      for transfer in WCSession.default.outstandingUserInfoTransfers
      where isSuperseded(transfer.userInfo) {
        transfer.cancel()
      }
    }
  }
#endif
