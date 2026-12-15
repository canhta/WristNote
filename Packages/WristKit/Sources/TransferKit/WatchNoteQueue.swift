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

/// Notes and their statuses on their way to the Watch. While the Watch is out
/// of range, each status would queue behind the last, and the Watch would
/// replay them all on return. Only the newest message about a Note matters
/// then, so sending one cancels the statuses of that Note still waiting.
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
