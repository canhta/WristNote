import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import DestinationKit

/// A key store that can't be read, as before the iPhone's first unlock.
private struct LockedKeyStore: KeyStore {
  struct Locked: Error {}
  func value(for account: String) throws -> String? { throw Locked() }
  func set(_ value: String?, for account: String) throws { throw Locked() }
}

@Suite struct WebhookDestinationTests {
  static let address = "https://hooks.example.com/catch/SECRETPATH"
  static let recordedAt = Date(timeIntervalSince1970: 1_797_235_200)

  let suiteName = UUID().uuidString
  let keyStore = InMemoryKeyStore()
  var settings: WebhookSettings { WebhookSettings(keyStore: keyStore, suiteName: suiteName) }

  func connect(token: String = "") throws {
    try settings.setConnection(
      try #require(WebhookConnection(address: Self.address, token: token)))
  }

  func destination(_ transport: StubTransport) -> WebhookDestination {
    WebhookDestination(
      settings: settings, transport: transport, locale: Locale(identifier: "en_US"),
      timeZone: .gmt)
  }

  func delivery(isTranscriptOnly: Bool = false) -> Delivery {
    Delivery(
      noteID: UUID(), recordedAt: Self.recordedAt, title: "Deck for Lan",
      oneLiner: "Send Lan the deck.", mode: .memo, isPartial: false,
      items: [
        ItemContent(
          kind: .commitment, text: "Send Lan the deck.", wristText: "Deck", owner: .me,
          due: Self.recordedAt, confidence: 0.9,
          evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))
      ],
      transcript: ["I told Lan about it.", "She gets the deck."],
      isTranscriptOnly: isTranscriptOnly)
  }

  /// The JSON of the one request that was sent.
  func sent(_ transport: StubTransport) async throws -> [String: Any] {
    let requests = await transport.requests
    #expect(requests.count == 1)
    let body = try #require(requests.first?.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
  }

  func sent(_ content: ShareContent, of delivery: Delivery) async throws -> [String: Any] {
    try connect()
    settings.content = content
    let transport = StubTransport([.response(status: 200, body: "")])
    #expect(await destination(transport).deliver(delivery) == .delivered)
    return try await sent(transport)
  }

  @Test func nothingGoesAnywhereUntilTheWearerSavesAnAddressAndTurnsItOn() async throws {
    let transport = StubTransport([])
    let webhook = destination(transport)
    #expect(!webhook.isSetUp)
    #expect(await !webhook.isEnabled())
    #expect(await webhook.deliver(delivery()) == .failed)
    #expect(await transport.requests.isEmpty)

    try connect()
    #expect(webhook.isSetUp)
    #expect(await !webhook.isEnabled())
    settings.isEnabled = true
    #expect(await webhook.isEnabled())
  }

  @Test func theNoteIsPostedAsJSONWithoutItsTranscript() async throws {
    let delivery = delivery()
    let sent = try await sent(.note, of: delivery)

    #expect(sent["event"] as? String == "note")
    #expect(sent["id"] as? String == delivery.noteID.uuidString)
    #expect(sent["title"] as? String == "Deck for Lan")
    #expect(sent["summary"] as? String == "Send Lan the deck.")
    #expect(sent["recordedAt"] as? String == "2026-12-14T08:00:00Z")
    #expect(sent["link"] as? String == "wristnote://note/\(delivery.noteID.uuidString)")
    let item = try #require((sent["items"] as? [[String: Any]])?.first)
    #expect(item["kind"] as? String == "commitment")
    #expect(item["isDone"] as? Bool == false)
    #expect(sent["transcript"] == nil)
    #expect((sent["text"] as? String)?.contains("I told Lan") == false)
  }

  @Test func theTranscriptIsPostedWithoutTheSummaryOrItems() async throws {
    let sent = try await sent(.transcript, of: delivery())

    #expect(sent["transcript"] as? String == "I told Lan about it.\n\nShe gets the deck.")
    #expect(sent["summary"] == nil)
    #expect(sent["items"] == nil)
    #expect((sent["text"] as? String)?.contains("Commitments") == false)
  }

  @Test func theNoteAndTranscriptArePostedTogether() async throws {
    let sent = try await sent(.noteAndTranscript, of: delivery())

    #expect(sent["transcript"] != nil)
    #expect(sent["summary"] != nil)
    #expect(sent["items"] != nil)
  }

  @Test func aNoteThatIsOnlyItsTranscriptIsPostedAsItsTranscript() async throws {
    let sent = try await sent(.note, of: delivery(isTranscriptOnly: true))

    #expect(sent["transcript"] != nil)
    #expect(sent["items"] == nil)
  }

  @Test func theTokenGoesOnlyInTheAuthorizationHeader() async throws {
    try connect(token: " TOKEN123 \n")
    let transport = StubTransport([.response(status: 204, body: "")])
    _ = await destination(transport).deliver(delivery())

    let request = try #require(await transport.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == Self.address)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer TOKEN123")
    let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
    #expect(!body.contains("TOKEN123"))
  }

  @Test(arguments: [408, 425, 429, 500, 503])
  func aBusyAddressIsWorthTryingAgain(status: Int) async throws {
    try connect()
    let transport = StubTransport([.response(status: status, body: "")])
    #expect(await destination(transport).deliver(delivery()) == .unreachable)
    #expect(settings.lastSentAt == nil)
  }

  @Test(arguments: [302, 400, 401, 404, 410])
  func aRefusalIsFinal(status: Int) async throws {
    try connect()
    let transport = StubTransport([.response(status: status, body: "")])
    #expect(await destination(transport).deliver(delivery()) == .failed)
  }

  @Test func noNetworkIsWorthTryingAgain() async throws {
    try connect()
    let transport = StubTransport([.networkFailure])
    #expect(await destination(transport).deliver(delivery()) == .unreachable)
  }

  @Test func aLockedKeychainLosesNothing() async {
    let transport = StubTransport([])
    let webhook = WebhookDestination(
      settings: WebhookSettings(keyStore: LockedKeyStore(), suiteName: suiteName),
      transport: transport)
    #expect(webhook.isSetUp)
    #expect(await webhook.deliver(delivery()) == .unreachable)
    #expect(await transport.requests.isEmpty)
  }

  @Test(arguments: [
    "", "hooks.example.com/catch", "http://hooks.example.com/catch", "https://",
    "https://me:secret@hooks.example.com/catch",
  ])
  func anAddressThatIsNotAPlainHTTPSOneIsRefused(address: String) {
    #expect(WebhookConnection(address: address) == nil)
  }

  @Test func aTokenWithASpaceInsideIsRefused() {
    #expect(WebhookConnection(address: Self.address, token: "a\nb") == nil)
  }

  @Test func theAddressAndTokenAreKeptOnlyInTheKeyStoreAndRemovedFromIt() throws {
    try connect(token: "TOKEN123")
    settings.isEnabled = true
    settings.content = .transcript
    #expect(try settings.connection()?.host == "hooks.example.com")
    #expect(keyStore.allValues.count == 1)
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    for (_, value) in defaults.persistentDomain(forName: suiteName) ?? [:] {
      #expect(!"\(value)".contains("SECRETPATH"))
      #expect(!"\(value)".contains("TOKEN123"))
    }

    try settings.setConnection(nil)
    #expect(keyStore.allValues.isEmpty)
    #expect(!settings.isEnabled)
    #expect(settings.content == .note)
  }

  @Test func aTestSaysItIsOneAndHowTheAddressAnswered() async throws {
    let connection = try #require(WebhookConnection(address: Self.address))
    let transport = StubTransport([
      .response(status: 200, body: ""), .response(status: 404, body: ""), .networkFailure,
    ])
    let test = WebhookTest(transport: transport)

    #expect(await test.send(to: connection) == .accepted)
    #expect(try await sent(transport)["event"] as? String == "test")
    #expect(await test.send(to: connection) == .refused(status: 404))
    #expect(await test.send(to: connection) == .unreachable)
  }
}
