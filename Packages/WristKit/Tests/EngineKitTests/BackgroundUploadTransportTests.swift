import Foundation
import Synchronization
import Testing

@testable import EngineKit

/// Stands in for the server behind a URLSession: answers each host with its
/// scripted reply and keeps the request bodies it was sent.
final class ScriptedServer: URLProtocol {
  enum Reply: Sendable {
    case response(status: Int, body: String)
    /// Answers only once the test calls `release(_:)`.
    case held(status: Int, body: String)
    case failure(URLError.Code)
  }

  private static let replies = Mutex<[String: Reply]>([:])
  private static let bodies = Mutex<[String: Data]>([:])
  private static let counts = Mutex<[String: Int]>([:])
  /// Requests to held hosts not yet released, and the hosts released.
  private static let holds = Mutex<(waiting: [String: [ScriptedServer]], released: Set<String>)>(
    ([:], []))

  /// A host that answers with `reply`.
  static func host(answering reply: Reply) -> String {
    let host = "\(UUID().uuidString.lowercased()).test"
    replies.withLock { $0[host] = reply }
    return host
  }

  static func body(sentTo host: String) -> Data? {
    bodies.withLock { $0[host] }
  }

  /// How many requests reached `host`.
  static func requestCount(_ host: String) -> Int {
    counts.withLock { $0[host, default: 0] }
  }

  /// Lets a held host answer the requests waiting on it and any later ones.
  static func release(_ host: String) {
    holds.withLock { holds in
      holds.released.insert(host)
      for server in holds.waiting.removeValue(forKey: host) ?? [] { server.answerHeld(host) }
    }
  }

  private func answerHeld(_ host: String) {
    guard let url = request.url,
      case .held(let status, let body) = Self.replies.withLock({ $0[host] })
    else { return }
    answer(url: url, status: status, body: body)
  }

  override static func canInit(with request: URLRequest) -> Bool { true }
  override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url, let host = url.host() else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    Self.bodies.withLock { $0[host] = Self.read(request) }
    Self.counts.withLock { $0[host, default: 0] += 1 }
    switch Self.replies.withLock({ $0[host] }) {
    case .held:
      Self.holds.withLock { holds in
        if holds.released.contains(host) {
          answerHeld(host)
        } else {
          holds.waiting[host, default: []].append(self)
        }
      }
    case .response(let status, let body):
      answer(url: url, status: status, body: body)
    case .failure(let code):
      client?.urlProtocol(self, didFailWithError: URLError(code))
    case nil:
      client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
    }
  }

  private func answer(url: URL, status: Int, body: String) {
    guard
      let response = HTTPURLResponse(
        url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
    else { return }
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    // Two pieces, as a real reply may arrive.
    let data = Data(body.utf8)
    let half = data.count / 2
    client?.urlProtocol(self, didLoad: data.prefix(half))
    client?.urlProtocol(self, didLoad: data.dropFirst(half))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}

  private static func read(_ request: URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
      let count = stream.read(&buffer, maxLength: buffer.count)
      guard count > 0 else { break }
      data.append(buffer, count: count)
    }
    return data
  }
}

/// The background-capable transport sends each request's body from a file,
/// as a background URLSession requires, and hands back the reply like any
/// other transport.
@Suite struct BackgroundUploadTransportTests {
  let uploads: URL
  let transport: BackgroundUploadTransport
  let noteID = UUID()

  init() throws {
    uploads = FileManager.default.temporaryDirectory
      .appending(path: "BackgroundUploadTransportTests-\(UUID().uuidString)")
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ScriptedServer.self]
    transport = try BackgroundUploadTransport(
      configuration: configuration, uploads: uploads,
      replies: KeptReplies(
        directory: uploads.deletingLastPathComponent().appending(
          path: "Replies-\(UUID().uuidString)")))
  }

  func request(to host: String, body: Data) -> URLRequest {
    var request = URLRequest(url: URL(string: "https://\(host)/v1/audio/transcriptions")!)
    request.httpMethod = "POST"
    request.setValue("multipart/form-data; boundary=b", forHTTPHeaderField: "Content-Type")
    request.httpBody = body
    return request
  }

  func uploadFiles() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: uploads.path(percentEncoded: false))
  }

  @Test func theReplyComesBackWithItsStatusAndWholeBody() async throws {
    let reply = #"{"text": "Send the deck by Friday."}"#
    let host = ScriptedServer.host(answering: .response(status: 200, body: reply))

    let (data, response) = try await transport.send(
      request(to: host, body: Data("audio".utf8)), for: noteID)

    #expect(response.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self) == reply)
  }

  @Test func theRequestBodyReachesTheServerAndItsFileIsRemovedAfterwards() async throws {
    let body = Data((0..<100_000).map { UInt8($0 % 251) })
    let host = ScriptedServer.host(answering: .response(status: 200, body: "{}"))

    _ = try await transport.send(request(to: host, body: body), for: noteID)

    #expect(ScriptedServer.body(sentTo: host) == body)
    #expect(try uploadFiles().isEmpty)
  }

  @Test func anErrorStatusIsAReplyNotAFailure() async throws {
    let reply = #"{"error": {"code": "rate_limit_exceeded"}}"#
    let host = ScriptedServer.host(answering: .response(status: 429, body: reply))

    let (data, response) = try await transport.send(request(to: host, body: Data()), for: noteID)

    #expect(response.statusCode == 429)
    #expect(String(decoding: data, as: UTF8.self) == reply)
  }

  @Test func aLostConnectionThrowsAURLErrorAndRemovesTheBodyFile() async throws {
    let host = ScriptedServer.host(answering: .failure(.networkConnectionLost))

    await #expect(throws: URLError.self) {
      try await transport.send(request(to: host, body: Data("audio".utf8)), for: noteID)
    }
    #expect(try uploadFiles().isEmpty)
  }

  @Test func requestsInFlightTogetherEachGetTheirOwnReply() async throws {
    let hosts = (0..<4).map {
      ScriptedServer.host(answering: .response(status: 200, body: "reply \($0)"))
    }

    let replies = try await withThrowingTaskGroup(of: String.self) { group in
      for host in hosts {
        group.addTask {
          let (data, _) = try await transport.send(
            request(to: host, body: Data(host.utf8)), for: noteID)
          return String(decoding: data, as: UTF8.self)
        }
      }
      return try await group.reduce(into: Set<String>()) { $0.insert($1) }
    }

    #expect(replies == Set((0..<4).map { "reply \($0)" }))
  }

  @Test func eventsDeliveredWaitsForTheSessionToFinishItsBackgroundEvents() async throws {
    let finished = Mutex(false)
    let waiter = Task {
      await transport.eventsDelivered()
      finished.withLock { $0 = true }
    }
    try await Task.sleep(for: .milliseconds(50))
    #expect(finished.withLock { $0 } == false)

    transport.sessionFinishedEvents()
    await waiter.value
    #expect(finished.withLock { $0 })
  }

  @Test func eventsDeliveredReturnsAtOnceWhenTheSessionFinishedBeforeItWasAsked() async {
    transport.sessionFinishedEvents()
    await transport.eventsDelivered()
  }
}

/// A transport started while the app is on screen goes through the
/// background-capable one, so it survives the app being suspended; one
/// started in the background goes through the ordinary one, which the system
/// runs at once rather than at its discretion.
@Suite struct AppStateTransportTests {
  actor Recording: HTTPTransport {
    private(set) var count = 0
    func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
      count += 1
      guard
        let response = HTTPURLResponse(
          url: URL(fileURLWithPath: "/"), statusCode: 200, httpVersion: nil, headerFields: nil)
      else { throw URLError(.badServerResponse) }
      return (Data(), response)
    }
  }

  @Test func whileTheAppIsActiveRequestsGoThroughTheBackgroundCapableTransport() async throws {
    let active = Mutex(true)
    let background = Recording()
    let foreground = Recording()
    let transport = AppStateTransport(
      whileActive: background, otherwise: foreground, isActive: { active.withLock { $0 } })
    let request = URLRequest(url: URL(string: "https://example.test")!)

    _ = try await transport.send(request, for: UUID())
    active.withLock { $0 = false }
    _ = try await transport.send(request, for: UUID())

    #expect(await background.count == 1)
    #expect(await foreground.count == 1)
  }
}
