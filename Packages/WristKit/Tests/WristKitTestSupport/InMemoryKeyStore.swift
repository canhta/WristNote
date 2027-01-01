import EngineKit
import NoteKit
import Synchronization

/// A key store that keeps entries in memory, standing in for the Keychain.
public final class InMemoryKeyStore: KeyStore {
  private let entries = Mutex<[String: String]>([:])

  public init() {}

  public func value(for account: String) throws -> String? {
    entries.withLock { $0[account] }
  }

  public func set(_ value: String?, for account: String) throws {
    entries.withLock { $0[account] = value }
  }

  /// Every stored value, to check where a secret ended up.
  public var allValues: [String] {
    entries.withLock { Array($0.values) }
  }
}
