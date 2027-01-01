import Foundation
import NoteKit

/// Where a webhook is, and the token its service asked for, if any. Both are
/// secrets: whoever has the address can usually post to it.
public struct WebhookConnection: Codable, Hashable, Sendable {
  public let url: URL
  public let token: String?

  /// Nil unless `address` is an `https` address with a host and no name or
  /// password in it, and `token` has no space or line break inside.
  public init?(address: String, token: String = "") {
    let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: address), url.scheme?.lowercased() == "https",
      let host = url.host(), !host.isEmpty, url.user() == nil, url.password() == nil,
      !token.contains(where: \.isWhitespace)
    else { return nil }
    self.url = url
    self.token = token.isEmpty ? nil : token
  }

  /// What the Wearer is shown of the address: who receives the Notes.
  public var host: String { url.host() ?? "" }
}

/// The Wearer's choices for the Webhook Destination: the connection, in the
/// Keychain, and in the defaults whether every Note is sent and what of it.
public struct WebhookSettings: Sendable {
  private static let account = "connection"
  private static let enabledKey = "webhook.enabled"
  private static let contentKey = "webhook.content"
  private static let lastSentKey = "webhook.lastSent"

  private let keyStore: any KeyStore
  private let suiteName: String?

  /// - Parameter suiteName: The defaults domain that holds the choices; nil
  ///   is the app's own.
  public init(keyStore: any KeyStore, suiteName: String? = nil) {
    self.keyStore = keyStore
    self.suiteName = suiteName
  }

  private var defaults: UserDefaults {
    suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
  }

  /// The saved connection; nil when there is none.
  public func connection() throws -> WebhookConnection? {
    guard let stored = try keyStore.value(for: Self.account) else { return nil }
    return try JSONDecoder().decode(WebhookConnection.self, from: Data(stored.utf8))
  }

  /// Saves the connection, or with nil removes it and all that goes with it.
  public func setConnection(_ connection: WebhookConnection?) throws {
    guard let connection else {
      try keyStore.set(nil, for: Self.account)
      for key in [Self.enabledKey, Self.contentKey, Self.lastSentKey] {
        defaults.removeObject(forKey: key)
      }
      return
    }
    let encoded = try JSONEncoder().encode(connection)
    try keyStore.set(String(decoding: encoded, as: UTF8.self), for: Self.account)
  }

  /// Whether every Note is sent. Off until the Wearer turns it on.
  public var isEnabled: Bool {
    get { defaults.bool(forKey: Self.enabledKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
  }

  /// What is sent of each Note.
  public var content: ShareContent {
    get { defaults.string(forKey: Self.contentKey).flatMap(ShareContent.init) ?? .note }
    nonmutating set { defaults.set(newValue.rawValue, forKey: Self.contentKey) }
  }

  /// When a Note last arrived.
  public internal(set) var lastSentAt: Date? {
    get { defaults.object(forKey: Self.lastSentKey) as? Date }
    nonmutating set { defaults.set(newValue, forKey: Self.lastSentKey) }
  }
}

/// Sends a test to a saved webhook, for its settings page.
public struct WebhookTest: Sendable {
  private let client: WebhookClient

  public init(transport: any HTTPTransport) {
    client = WebhookClient(transport: transport)
  }

  public func send(
    to connection: WebhookConnection, locale: Locale = .current
  ) async -> WebhookReply {
    await client.post(WebhookPayload(testIn: locale), to: connection)
  }
}
