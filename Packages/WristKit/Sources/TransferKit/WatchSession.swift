import Foundation

/// How far a message from the iPhone can get now.
public enum WatchReach: Sendable {
  /// The session is not activated: before activation completes, or while the
  /// Wearer switches to another Watch. WCSession takes nothing.
  case notActivated
  /// There is no Watch app to send to.
  case noWatchApp
  /// The session takes messages and delivers them once the Watch is in range.
  case watchApp
}

/// The iPhone's side of a WCSession, or a stand-in for it in tests.
public protocol WatchSession: Sendable {
  var reach: WatchReach { get }
  func transferUserInfo(_ userInfo: [String: Any])
  /// Cancels every user-info transfer that has not reached the Watch yet and
  /// whose dictionary the closure accepts.
  func cancelOutstanding(where isSuperseded: ([String: Any]) -> Bool)
  func transferFile(_ file: URL, metadata: [String: Any])
  /// Replaces the state the Watch reads when it launches.
  func updateApplicationContext(_ context: [String: Any]) throws
}

#if os(iOS)
  import WatchConnectivity

  /// `WatchSession` over the default WCSession.
  public struct DefaultWatchSession: WatchSession {
    public init() {}

    public var reach: WatchReach {
      guard WCSession.isSupported() else { return .noWatchApp }
      let session = WCSession.default
      guard session.activationState == .activated else { return .notActivated }
      return session.isPaired && session.isWatchAppInstalled ? .watchApp : .noWatchApp
    }

    public func transferUserInfo(_ userInfo: [String: Any]) {
      WCSession.default.transferUserInfo(userInfo)
    }

    public func cancelOutstanding(where isSuperseded: ([String: Any]) -> Bool) {
      for transfer in WCSession.default.outstandingUserInfoTransfers
      where isSuperseded(transfer.userInfo) {
        transfer.cancel()
      }
    }

    public func transferFile(_ file: URL, metadata: [String: Any]) {
      WCSession.default.transferFile(file, metadata: metadata)
    }

    public func updateApplicationContext(_ context: [String: Any]) throws {
      try WCSession.default.updateApplicationContext(context)
    }
  }
#endif
