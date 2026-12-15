import Foundation

/// What the Wearer is told before any audio goes to OpenAI (App Review
/// 5.1.2(i)). Accepting records its version, so a changed text asks again.
public struct OpenAIDisclosure: Hashable, Sendable {
  /// One short fact the Wearer reads before agreeing.
  public struct Fact: Hashable, Sendable {
    public let title: String
    public let text: String
  }

  public let version: Int
  public let title: String
  public let facts: [Fact]

  public static let current = OpenAIDisclosure(
    version: 1,
    title: "Your audio goes to OpenAI",
    facts: [
      Fact(
        title: "What is sent",
        text: """
          With your own OpenAI key, every Recording's audio is sent from this iPhone \
          to OpenAI to be transcribed, and its transcript is sent to OpenAI to write \
          the Note.
          """),
      Fact(
        title: "Who bills it",
        text: """
          OpenAI bills your key for this. WristNote has no server and \
          never sees your audio, your transcripts or your key.
          """),
      Fact(
        title: "Where your key lives",
        text: "Your key stays in this iPhone's Keychain and is never synced or shown again."),
    ]
  )
}

/// Whether the OpenAI Engine may run: only once the Wearer has accepted the
/// current disclosure and saved a key. Both live in the key store; the key is
/// read from it each time an Engine is made and handed only to that Engine.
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

  /// Forgets the key and the acceptance.
  public func reset() throws {
    try keyStore.set(nil, for: Self.keyAccount)
    try keyStore.set(nil, for: Self.disclosureAccount)
  }

  /// Whether the current disclosure is accepted and a key is saved.
  public func isReady() throws -> Bool {
    try hasAcceptedCurrentDisclosure() && keyStore.value(for: Self.keyAccount) != nil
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
    try keyStore.value(for: Self.disclosureAccount) == String(OpenAIDisclosure.current.version)
  }

  public enum SetupError: Error, Equatable {
    case emptyKey
  }
}
