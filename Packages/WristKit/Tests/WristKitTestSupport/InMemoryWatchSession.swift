import Foundation
import Synchronization
import TransferKit

/// Stands in for the iPhone's WCSession. What is sent waits in its queue, as
/// property lists, the form the real one carries, and can be cancelled until
/// it is delivered; with an inbox it reaches the Watch at once. The test
/// decides how far the session reaches.
public final class InMemoryWatchSession: WatchSession {
  private struct State {
    var reach: WatchReach
    var queued: [Data] = []
    var files: [(url: URL, metadata: Data)] = []
    var context: Data?
  }

  private let state: Mutex<State>
  private let inbox: WatchInbox?

  public init(reach: WatchReach = .watchApp, deliveringTo inbox: WatchInbox? = nil) {
    state = Mutex(State(reach: reach))
    self.inbox = inbox
  }

  public var reach: WatchReach {
    get { state.withLock { $0.reach } }
    set { state.withLock { $0.reach = newValue } }
  }

  /// What waits for the Watch to come back in range, in order.
  public var queued: [[String: Any]] {
    state.withLock { $0.queued }.map(Self.dictionary)
  }

  /// Every file transfer started, in order.
  public var files: [(url: URL, metadata: [String: Any])] {
    state.withLock { $0.files.map { ($0.url, $0.metadata) } }
      .map { ($0.0, Self.dictionary($0.1)) }
  }

  /// The latest application context, which a Watch reads when it launches.
  public var applicationContext: [String: Any] {
    state.withLock { $0.context }.map(Self.dictionary) ?? [:]
  }

  /// The Watch came back in range: everything queued is delivered, in order.
  public func deliverAll() -> [[String: Any]] {
    let delivered = queued
    state.withLock { $0.queued = [] }
    return delivered
  }

  public func transferUserInfo(_ userInfo: [String: Any]) {
    let data = Self.data(userInfo)
    if let inbox {
      inbox.receive(Self.dictionary(data))
    } else {
      state.withLock { $0.queued.append(data) }
    }
  }

  public func cancelOutstanding(where isSuperseded: ([String: Any]) -> Bool) {
    let kept = state.withLock { $0.queued }.filter { !isSuperseded(Self.dictionary($0)) }
    state.withLock { $0.queued = kept }
  }

  public func transferFile(_ file: URL, metadata: [String: Any]) {
    let metadata = Self.data(metadata)
    state.withLock { $0.files.append((file, metadata)) }
  }

  public func updateApplicationContext(_ context: [String: Any]) throws {
    let data = Self.data(context)
    state.withLock { $0.context = data }
  }

  /// Traps on a dictionary WCSession would refuse.
  private static func data(_ dictionary: [String: Any]) -> Data {
    do {
      return try PropertyListSerialization.data(
        fromPropertyList: dictionary, format: .binary, options: 0)
    } catch {
      preconditionFailure("Not a property list: \(error)")
    }
  }

  private static func dictionary(_ data: Data) -> [String: Any] {
    let list = try? PropertyListSerialization.propertyList(from: data, format: nil)
    return list as? [String: Any] ?? [:]
  }
}
