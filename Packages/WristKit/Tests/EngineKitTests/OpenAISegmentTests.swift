import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

/// An HTTP layer that answers each request from its content, holds every
/// reply for `delay`, and counts how many requests were in flight at once.
actor RoutingTransport: HTTPTransport {
  private let delay: Duration
  private let reply: @Sendable (URLRequest) -> StubTransport.Reply
  private(set) var requests: [URLRequest] = []
  private(set) var maxInFlight = 0
  private var inFlight = 0

  init(delay: Duration = .zero, reply: @escaping @Sendable (URLRequest) -> StubTransport.Reply) {
    self.delay = delay
    self.reply = reply
  }

  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    inFlight += 1
    maxInFlight = max(maxInFlight, inFlight)
    defer { inFlight -= 1 }
    if delay > .zero { try await Task.sleep(for: delay) }
    return try await StubTransport([reply(request)]).send(request, for: noteID)
  }

  /// The transcription requests, by the Segment ID in their file name.
  var transcriptionRequests: [Int: URLRequest] {
    var byID: [Int: URLRequest] = [:]
    for request in requests where request.url?.path() == "/v1/audio/transcriptions" {
      if let id = request.segmentID { byID[id] = request }
    }
    return byID
  }
}

extension URLRequest {
  /// The Segment ID a transcription request uploads, from `segment-<id>.m4a`.
  var segmentID: Int? {
    guard let name = bodyText.components(separatedBy: "filename=\"segment-").dropFirst().first
    else { return nil }
    return Int(name.prefix { $0.isNumber })
  }
}

@Suite struct OpenAISegmentTests {
  private func engine(_ transport: RoutingTransport) -> OpenAIEngine {
    OpenAIEngine(apiKey: "sk-test-not-a-real-key", transport: transport)
  }

  /// `count` Segments of 20 s each, back to back on the Engine timeline.
  private func segments(_ count: Int) throws -> [SegmentAudio] {
    try (0..<count).map { id in
      SegmentAudio(
        id: id,
        audio: try EngineFixture.audioFile(),
        startMilliseconds: id * 20_000,
        durationMilliseconds: 20_000
      )
    }
  }

  /// Transcribes Segment `id` as `text(id)` and extracts `note`.
  private static func replies(
    text: @escaping @Sendable (Int) -> String = { "Words of segment \($0)." },
    note: @escaping @Sendable () -> [String: Any] = { OpenAIReply.memoNote }
  ) -> @Sendable (URLRequest) -> StubTransport.Reply {
    { request in
      if let id = request.segmentID {
        return OpenAIReply.transcription(text(id), seconds: 20)
      }
      return OpenAIReply.extraction(note())
    }
  }

  @Test func eachSegmentIsTranscribedOnItsOwnAndKeepsItsIDAndPlace() async throws {
    let transport = RoutingTransport(reply: Self.replies())

    let result = try await engine(transport).makeNote(
      from: EngineFixture.input(segments: try segments(3)))

    #expect(
      result.draft.segments == [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 20_000, text: "Words of segment 0."),
        Segment(
          id: 1, startMilliseconds: 20_000, durationMilliseconds: 20_000,
          text: "Words of segment 1."),
        Segment(
          id: 2, startMilliseconds: 40_000, durationMilliseconds: 20_000,
          text: "Words of segment 2."),
      ])
    #expect(await transport.transcriptionRequests.keys.sorted() == [0, 1, 2])
    #expect(result.usage.audioSeconds == 60)
    let extraction = try #require(await transport.requests.last)
    let input = try #require(extraction.jsonBody["input"] as? String)
    #expect(
      input.contains(
        "[0] Words of segment 0.\n[1] Words of segment 1.\n[2] Words of segment 2."))
  }

  @Test func atMostFourSegmentsAreTranscribedAtOnce() async throws {
    let transport = RoutingTransport(delay: .milliseconds(30), reply: Self.replies())

    let result = try await engine(transport).makeNote(
      from: EngineFixture.input(segments: try segments(12)))

    #expect(result.draft.segments.map(\.id) == Array(0..<12))
    #expect(await transport.transcriptionRequests.count == 12)
    #expect(await transport.maxInFlight == 4)
  }

  @Test func aSegmentCarriesThePreviousSegmentsTailAsItsPrompt() async throws {
    let words = (1...80).map { "word\($0)" }.joined(separator: " ")
    let transport = RoutingTransport(reply: Self.replies { "Segment \($0) says\n\(words)." })

    _ = try await engine(transport).makeNote(
      from: EngineFixture.input(segments: try segments(8)))

    // Eight Segments run as four runs of two, so each run's second Segment
    // follows the Segment before it.
    let requests = await transport.transcriptionRequests
    for id in [1, 3, 5, 7] {
      let prompt = try #require(requests[id]?.formValues("prompt").first)
      #expect(prompt.hasPrefix((try Prompt.transcriptionContext.text())))
      #expect(prompt.hasSuffix("word79 word80."))
      #expect(!prompt.contains("Segment \(id - 1) says"))
      #expect(!prompt.contains("\n"))
    }
    for id in [0, 2, 4, 6] {
      #expect(requests[id]?.formValues("prompt") == [(try Prompt.transcriptionContext.text())])
    }
  }

  @Test func aSegmentThatCannotBeTranscribedFailsTheNote() async throws {
    let transport = RoutingTransport { request in
      request.segmentID == 2
        ? OpenAIReply.error(status: 400, code: "invalid_value", param: "file")
        : Self.replies()(request)
    }

    await #expect(throws: EngineError.rejected(status: 400, code: "invalid_value", param: "file")) {
      try await engine(transport).makeNote(from: EngineFixture.input(segments: try segments(6)))
    }
    #expect(await transport.requests.allSatisfy { $0.url?.path() != "/v1/responses" })
  }

  // MARK: Evidence

  /// Segment 1 (20 s to 40 s on the Engine timeline) says 130 characters of
  /// filler, the promise, then 130 more.
  static let filler = String(repeating: "filler words ", count: 10)
  static let promise = "I will send the deck by Friday. "

  /// The Engine's Evidence timestamp for one Item quoting `quote` from Segment 1.
  private func evidenceTimestamp(quote: String, segmentIDs: [Int] = [1]) async throws -> Int? {
    let transport = RoutingTransport(
      reply: Self.replies(
        text: { $0 == 1 ? Self.filler + Self.promise + Self.filler : "Other words." },
        note: {
          var note = OpenAIReply.memoNote
          note["items"] = [OpenAIEngineTests.item(segmentIDs: segmentIDs, quote: quote)]
          return note
        }))
    let result = try await engine(transport).makeNote(
      from: EngineFixture.input(segments: try segments(3)))
    return result.draft.items.first?.evidence.timestampMilliseconds
  }

  @Test func evidenceIsPlacedWhereItsQuoteFallsInTheSegment() async throws {
    // 130 of 292 characters in: about 45% of the way through 20 s.
    let timestamp = try #require(await evidenceTimestamp(quote: "I will send the deck"))
    #expect((28_500...29_500).contains(timestamp), "\(timestamp) ms")
  }

  @Test func aQuoteIsFoundWhateverItsCaseAndPunctuation() async throws {
    let timestamp = try #require(await evidenceTimestamp(quote: "i will, send the DECK"))
    #expect((28_500...29_500).contains(timestamp), "\(timestamp) ms")
  }

  @Test func evidenceWhoseQuoteIsNotInTheSegmentStartsAtTheSegment() async throws {
    #expect(try await evidenceTimestamp(quote: "words nobody said") == 20_000)
  }

  @Test func evidenceIsSoughtInTheFirstCitedSegment() async throws {
    #expect(try await evidenceTimestamp(quote: "Other words", segmentIDs: [2, 1]) == 40_000)
  }
}
