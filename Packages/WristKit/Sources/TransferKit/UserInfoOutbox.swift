import Foundation
import Synchronization

/// The Watch's side of a WCSession's user-info queue, or a stand-in for it in tests.
public protocol UserInfoSession: Sendable {
  /// Whether sending is allowed: WCSession forbids it before activation
  /// completes and while the session is inactive.
  var isActivated: Bool { get }
  func transferUserInfo(_ userInfo: [String: Any])
}

/// The Wearer's requests from the Watch, which must reach the iPhone even when
/// the session cannot send yet: to delete, retry or deliver a Note. They hold
/// IDs only. Each goes to the user-info queue at once while the session
/// is activated; otherwise it waits in the app's defaults, across relaunches,
/// and goes in order once activation completes.
public final class UserInfoOutbox: Sendable {
  private let session: any UserInfoSession
  private let suiteName: String?
  private let key: String
  private let lock = Mutex(())

  /// - Parameter suiteName: The defaults the waiting messages are kept in;
  ///   nil is the app's standard defaults.
  public init(session: any UserInfoSession, suiteName: String? = nil, key: String) {
    self.session = session
    self.suiteName = suiteName
    self.key = key
  }

  private var defaults: UserDefaults { UserDefaults(suiteName: suiteName) ?? .standard }

  public func send(_ userInfo: [String: Any]) {
    lock.withLock { _ in
      if session.isActivated {
        session.transferUserInfo(userInfo)
      } else {
        defaults.set(waiting() + [userInfo], forKey: key)
      }
    }
  }

  /// Sends at once when the session is activated; otherwise keeps nothing
  /// and returns false, for a message that is worth nothing later, such as
  /// a question the Wearer is waiting on.
  public func sendIfActivated(_ userInfo: [String: Any]) -> Bool {
    lock.withLock { _ in
      guard session.isActivated else { return false }
      session.transferUserInfo(userInfo)
      return true
    }
  }

  /// Sends everything that waited. Call it when activation completes.
  public func sessionActivated() {
    lock.withLock { _ in
      guard session.isActivated else { return }
      let waiting = waiting()
      defaults.removeObject(forKey: key)
      for userInfo in waiting { session.transferUserInfo(userInfo) }
    }
  }

  private func waiting() -> [[String: Any]] {
    defaults.array(forKey: key)?.compactMap { $0 as? [String: Any] } ?? []
  }
}

#if os(watchOS)
  import WatchConnectivity

  /// `UserInfoSession` over the default WCSession.
  public struct DefaultUserInfoSession: UserInfoSession {
    public init() {}

    public var isActivated: Bool {
      WCSession.isSupported() && WCSession.default.activationState == .activated
    }

    public func transferUserInfo(_ userInfo: [String: Any]) {
      WCSession.default.transferUserInfo(userInfo)
    }
  }
#endif
