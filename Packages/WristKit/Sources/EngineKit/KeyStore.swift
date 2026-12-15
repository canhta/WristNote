import Foundation
import Security

/// Where the Wearer's secrets and the consent that goes with them are kept.
/// The real store is the Keychain; tests use an in-memory one.
public protocol KeyStore: Sendable {
  func value(for account: String) throws -> String?
  /// Stores `value`, or removes the entry when it is nil.
  func set(_ value: String?, for account: String) throws
}

/// The iPhone Keychain, this device only: entries are never synced through
/// iCloud Keychain and never restored to another device. They are readable
/// after the first unlock, so a Note can be processed while the iPhone is
/// locked.
public struct KeychainKeyStore: KeyStore {
  public struct Failure: Error, Equatable {
    public let status: OSStatus
  }

  private let service: String

  public init(service: String = "com.canhta.wristnote.engine") {
    self.service = service
  }

  private func query(for account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
      kSecUseDataProtectionKeychain as String: true,
    ]
  }

  public func value(for account: String) throws -> String? {
    var query = query(for: account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw Failure(status: status) }
    guard let data = result as? Data else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  public func set(_ value: String?, for account: String) throws {
    let deleted = SecItemDelete(query(for: account) as CFDictionary)
    guard deleted == errSecSuccess || deleted == errSecItemNotFound else {
      throw Failure(status: deleted)
    }
    guard let value else { return }
    var item = query(for: account)
    item[kSecValueData as String] = Data(value.utf8)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let added = SecItemAdd(item as CFDictionary, nil)
    guard added == errSecSuccess else { throw Failure(status: added) }
  }
}
