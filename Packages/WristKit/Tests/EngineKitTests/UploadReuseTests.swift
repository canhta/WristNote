import Foundation
import Testing

@testable import EngineKit

/// A reply that arrives after its caller has gone, such as after the app was
/// quit mid-upload, is kept under its Note and answers the same request next
/// time, so the Wearer is not billed twice for it. It never answers a
/// different request.
@Suite struct UploadReuseTests {
  let uploads: URL
  let repliesFolder: URL
  let transport: BackgroundUploadTransport
  let foreground = ForegroundTransport()
  /// Whether the app is on screen; the background session is used only then.
  let app = AppState()
  let noteID = UUID()
  /// Where the replies kept for `noteID` are filed.
  var replies: URL { repliesFolder.appending(path: noteID.uuidString) }

  init() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "UploadReuseTests-\(UUID().uuidString)")
    uploads = root.appending(path: "Uploads")
    repliesFolder = root.appending(path: "Replies")
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ScriptedServer.self]
    let app = app
    transport = try BackgroundUploadTransport(
      configuration: configuration, uploads: uploads,
      replies: KeptReplies(directory: repliesFolder),
      foreground: foreground, isActive: { app.isActive })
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
    let caller = Task { try await transport.send(request, for: noteID) }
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

    let (data, response) = try await transport.send(
      request(to: host, audio: "segment 1"), for: noteID)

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

    _ = try await transport.send(request(to: host, audio: "segment 1"), for: noteID)
    _ = try await transport.send(request(to: host, audio: "segment 1"), for: noteID)

    #expect(ScriptedServer.requestCount(host) == 2)
  }

  @Test func aStoredReplyNeverAnswersADifferentRequest() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: "{}"))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }

    _ = try await transport.send(request(to: host, audio: "segment 2"), for: noteID)

    #expect(ScriptedServer.requestCount(host) == 2)
    #expect(files(in: replies).count == 1)
  }

  @Test func theSameRequestWhileTheFirstUploadIsInFlightJoinsIt() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: #"{"text":"Hi"}"#))
    try await abandon(request(to: host, audio: "segment 1"))

    let second = Task {
      try await transport.send(request(to: host, audio: "segment 1"), for: noteID)
    }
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

  @Test func aKeptReplyNeverAnswersTheSameRequestForAnotherNote() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: "{}"))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }

    _ = try await transport.send(request(to: host, audio: "segment 1"), for: UUID())

    #expect(ScriptedServer.requestCount(host) == 2)
    #expect(files(in: replies).count == 1)
  }

  // MARK: Whichever way the request would go (#28, #49)

  @Test func whileTheAppIsNotActiveARequestNothingAnswersGoesThroughTheForegroundTransport()
    async throws
  {
    let host = ScriptedServer.host(answering: .response(status: 200, body: "{}"))
    app.isActive = false

    let (data, _) = try await transport.send(request(to: host, audio: "segment 1"), for: noteID)

    #expect(String(decoding: data, as: UTF8.self) == "foreground")
    #expect(await foreground.count == 1)
    #expect(ScriptedServer.requestCount(host) == 0)
  }

  @Test func aKeptReplyAnswersTheSameRequestSentWhileTheAppIsNotActive() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: #"{"text":"Hi"}"#))
    try await abandon(request(to: host, audio: "segment 1"))
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }
    app.isActive = false

    let (data, _) = try await transport.send(request(to: host, audio: "segment 1"), for: noteID)

    #expect(String(decoding: data, as: UTF8.self) == #"{"text":"Hi"}"#)
    #expect(await foreground.count == 0)
    #expect(ScriptedServer.requestCount(host) == 1)
  }

  @Test func theSameRequestSentWhileTheAppIsNotActiveJoinsTheUploadInFlight() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: #"{"text":"Hi"}"#))
    try await abandon(request(to: host, audio: "segment 1"))
    app.isActive = false

    let second = Task {
      try await transport.send(request(to: host, audio: "segment 1"), for: noteID)
    }
    try await Task.sleep(for: .milliseconds(50))
    ScriptedServer.release(host)
    let (data, _) = try await second.value

    #expect(String(decoding: data, as: UTF8.self) == #"{"text":"Hi"}"#)
    #expect(await foreground.count == 0)
    #expect(ScriptedServer.requestCount(host) == 1)
  }

  // MARK: A removed Note leaves nothing behind

  @Test func removingANoteCancelsItsUploadAndNeverKeepsItsReply() async throws {
    let host = ScriptedServer.host(answering: .held(status: 200, body: #"{"text":"Hi"}"#))
    try await abandon(request(to: host, audio: "segment 1"))
    #expect(files(in: uploads).count == 1)

    try transport.remove(noteID: noteID)
    ScriptedServer.release(host)
    try await Task.sleep(for: .milliseconds(100))

    #expect(files(in: uploads).isEmpty)
    #expect(files(in: replies).isEmpty)
    _ = try await transport.send(request(to: host, audio: "segment 1"), for: noteID)
    #expect(ScriptedServer.requestCount(host) == 2)
  }

  @Test func removingANoteRemovesItsKeptRepliesAndLeavesOtherNotes() async throws {
    let other = UUID()
    let host = ScriptedServer.host(answering: .held(status: 200, body: "{}"))
    try await abandon(request(to: host, audio: "segment 1"))
    let otherCaller = Task {
      try await transport.send(request(to: host, audio: "segment 1"), for: other)
    }
    try await Task.sleep(for: .milliseconds(50))
    otherCaller.cancel()
    ScriptedServer.release(host)
    try await eventually { files(in: replies).count == 1 }
    let otherReplies = repliesFolder.appending(path: other.uuidString)
    try await eventually { files(in: otherReplies).count == 1 }

    try transport.remove(noteID: noteID)

    #expect(files(in: replies).isEmpty)
    #expect(files(in: otherReplies).count == 1)
  }
}
