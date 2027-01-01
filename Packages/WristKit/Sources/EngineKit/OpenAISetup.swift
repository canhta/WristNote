import Foundation
import NoteKit

/// What the Wearer is told before any audio goes to OpenAI (App Review
/// 5.1.2(i)). Accepting records its version, so a changed text asks again.
/// The words are in `Disclosure.xcstrings` in English and Vietnamese, which
/// share one version: change either text and `currentVersion` goes up
/// (`OpenAIDisclosureTests` holds the digest of both).
public struct OpenAIDisclosure: Hashable, Sendable {
  /// One short fact the Wearer reads before agreeing.
  public struct Fact: Hashable, Sendable {
    public let title: String
    public let text: String
  }

  /// Both languages' text is this version.
  public static let currentVersion = 2

  public let version: Int
  public let title: String
  public let facts: [Fact]

  /// The disclosure in the language of `locale`.
  public static func current(in locale: Locale = .current) -> OpenAIDisclosure {
    func fact(_ part: String) -> Fact {
      Fact(
        title: localized(key: "disclosure.\(part).title", in: locale),
        text: localized(key: "disclosure.\(part).text", in: locale))
    }
    return OpenAIDisclosure(
      version: currentVersion,
      title: localized(key: "disclosure.title", in: locale),
      facts: [fact("sent"), fact("billing"), fact("key")])
  }
}

/// Whether the OpenAI Engine may run: only once the Wearer has accepted the
/// current disclosure and saved a key. Both live in the key store; the key is
/// read from it each time an Engine is made and handed only to that Engine.
/// A key saved under an older disclosure stays: OpenAI shows a key only once,
/// so the Wearer agrees to the new text (`agree(to:)`) and keeps it.
public struct OpenAISetup: Sendable {
  static let keyAccount = "openai.key"
  static let disclosureAccount = "openai.disclosure"

  private let keyStore: any KeyStore
  private let transport: any HTTPTransport

  public init(keyStore: any KeyStore, transport: any HTTPTransport = URLSessionTransport()) {
    self.keyStore = keyStore
    self.transport = transport
  }

  /// Records the Wearer's acceptance of `disclosure` together with their key.
  public func accept(_ disclosure: OpenAIDisclosure, key: String) throws {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { throw SetupError.emptyKey }
    try keyStore.set(key, for: Self.keyAccount)
    try keyStore.set(String(disclosure.version), for: Self.disclosureAccount)
  }

  /// Records the Wearer's acceptance of `disclosure` for the key already
  /// saved. Without a saved key nothing is recorded: a key comes with its
  /// acceptance through `accept(_:key:)`.
  public func agree(to disclosure: OpenAIDisclosure) throws {
    guard try keyStore.value(for: Self.keyAccount) != nil else { throw SetupError.noKey }
    try keyStore.set(String(disclosure.version), for: Self.disclosureAccount)
  }

  /// Forgets the key and the acceptance.
  public func reset() throws {
    try keyStore.set(nil, for: Self.keyAccount)
    try keyStore.set(nil, for: Self.disclosureAccount)
  }

  /// Whether the current disclosure is accepted and a key is saved.
  public func isReady() throws -> Bool {
    try hasAcceptedCurrentDisclosure() && keyStore.value(for: Self.keyAccount) != nil
  }

  /// Whether a key is saved, whatever disclosure it was accepted under.
  public func hasKey() throws -> Bool {
    try keyStore.value(for: Self.keyAccount) != nil
  }

  /// Whether a key is saved but the disclosure the Wearer accepted with it
  /// is not the current one: they agree again before it is used.
  public func needsAgreement() throws -> Bool {
    try hasKey() && !hasAcceptedCurrentDisclosure()
  }

  /// The OpenAI Engine, or nil until the current disclosure is accepted and a
  /// key is saved.
  public func engine() throws -> OpenAIEngine? {
    guard try hasAcceptedCurrentDisclosure(),
      let key = try keyStore.value(for: Self.keyAccount)
    else { return nil }
    return OpenAIEngine(apiKey: key, transport: transport)
  }

  private func hasAcceptedCurrentDisclosure() throws -> Bool {
    try keyStore.value(for: Self.disclosureAccount) == String(OpenAIDisclosure.currentVersion)
  }

  public enum SetupError: Error, Equatable {
    case emptyKey
    /// Agreeing needs a saved key.
    case noKey
  }
}
