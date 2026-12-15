import Foundation
import Testing

@testable import EngineKit

/// A reply that arrives after its caller has gone, such as after the app was
/// quit mid-upload, is kept and answers the same request next time, so the
/// Wearer is not billed twice for it. It never answers a different request.
@Suite struct UploadReuseTests {
  let uploads: URL
  let replies: URL
  let transport: BackgroundUploadTransport

  init() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "UploadReuseTests-\(UUID().uuidString)")
    uploads = root.appending(path: "Uploads")
    replies = root.appending(path: "Replies")
    transport = try Self.transport(uploads: uploads, replies: replies)
  }

  static func transport(uploads: URL, replies: URL) throws -> BackgroundUploadTransport {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ScriptedServer.self]
    return try BackgroundUploadTransport(
      configuration: configuration, uploads: uploads, replies: replies)
  }

  /// A multipart request; each call draws a new boundary, as OpenAIEngine does.
  func request(to host: String, audio: String) -> URLRequest {
    let boundary = "WristNote-\(UUID().uuidString)"
    var request = URLRequest(url: URL(string: "https://\(host)/v1/audio/transcriptions")!)
    request.httpMethod = "POST"
    request.setValue(
      "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(
      """
      --\(boundary)\r
      Content-Disposition: form-data; name="file"; filename="segment.m4a"\r
      \r
      \(audio)\r
      --\(boundary)--\r

      """.utf8)
    return request
  }

  func files(in folder: URL) -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))
      ?? []
  }

  /// Waits until `condition` holds, for at most two seconds.
  func eventually(_ condition: () -> Bool) async throws {
    for _ in 0..<200 where !condition() {
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  /// Sends `request` from a caller that gives up before the reply arrives.
  func abandon(_ request: URLRequest) async throws {
    let caller = Task { try await transport.send(request) }
    try await Task.sleep(for: .milliseconds(50))
    caller.cancel()
    await #expect(throws: CancellationError.self) { try await caller.value }
  }

  @Test func aReplyWhoseCallerLeftAnswersTheSameRequestLaterWithoutUploadingAgain()
    async throws
  {
    let host = ScriptedServer.host(answering: .held(status: 200, body: #"{"text":"Hi"}"#))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }

    let (data, response) = try await transport.send(request(to: host, audio: "segment 1"))

    #expect(response.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self) == #"{"text":"Hi"}"#)
    #expect(ScriptedServer.requestCount(host) == 1)
    #expect(files(in: replies).isEmpty)
  }

  @Test func aStoredReplyAnswersOnlyOnce() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: "{}"))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }

    _ = try await transport.send(request(to: host, audio: "segment 1"))
    _ = try await transport.send(request(to: host, audio: "segment 1"))

    #expect(ScriptedServer.requestCount(host) == 2)
  }

  @Test func aStoredReplyNeverAnswersADifferentRequest() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: "{}"))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }

    _ = try await transport.send(request(to: host, audio: "segment 2"))

    #expect(ScriptedServer.requestCount(host) == 2)
    #expect(files(in: replies).count == 1)
  }

  @Test func theSameRequestWhileTheFirstUploadIsInFlightJoinsIt() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: #"{"text":"Hi"}"#))
    try await abandon(request(to: host, audio: "segment 1"))

    let second = Task { try await transport.send(request(to: host, audio: "segment 1")) }
    try await Task.sleep(for: .milliseconds(50))
    ScriptedServer.release(host)
    let (data, _) = try await second.value

    #expect(String(decoding: data, as: UTF8.self) == #"{"text":"Hi"}"#)
    #expect(ScriptedServer.requestCount(host) == 1)
    #expect(files(in: replies).isEmpty)
  }

  @Test func anErrorReplyWhoseCallerLeftIsNotKept() async throws {
    let host = ScriptedServer.host(answering: .held(status: 503, body: "{}"))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: uploads).isEmpty }
    try await Task.sleep(for: .milliseconds(50))

    #expect(files(in: replies).isEmpty)
  }

  @Test func storedRepliesOlderThanADayAreDeletedWhenTheTransportStarts() throws {
    try FileManager.default.createDirectory(at: replies, withIntermediateDirectories: true)
    let old = replies.appending(path: "old")
    let fresh = replies.appending(path: "fresh")
    try Data("{}".utf8).write(to: old)
    try Data("{}".utf8).write(to: fresh)
    try FileManager.default.setAttributes(
      [.modificationDate: Date.now.addingTimeInterval(-2 * 86_400)],
      ofItemAtPath: old.path(percentEncoded: false))

    _ = try Self.transport(uploads: uploads, replies: replies)

    #expect(files(in: replies) == ["fresh"])
  }
}
