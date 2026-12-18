import EngineKit
import Foundation
import NoteKit

/// The transport Eval's OpenAI calls go through (the app's Engine is not
/// changed: its requests are changed here). It adds up every reply's `usage`
/// in the ledger, and does two things that save money:
///
/// - Flex: every Responses call is sent with `service_tier: "flex"`, at half
///   of Standard. A `429 Resource Unavailable`, which is not charged, is sent
///   again with a growing wait and counted
///   (developers.openai.com/api/docs/guides/flex-processing). Flex is slow, so
///   the latency of a Flex run is not the app's: `flex: false` (`--standard`)
///   sends Standard for a run that measures latency.
/// - Transcription is paid once per audio and set of options for as long as
///   the transport lives: later runs, and the other side of a compare, get the
///   same text. It is kept in memory only, never on disk, so a golden
///   transcript is not kept. `reuseTranscriptions: false` (`--fresh`) pays each
///   one again, which a run that measures transcription's run-to-run spread
///   needs.
public struct CostSavingTransport: HTTPTransport {
  /// How a Flex request that finds no capacity is sent again.
  public struct FlexRetry: Sendable {
    public let maxRetries: Int
    public let baseDelay: Duration
    public let maxDelay: Duration
    public let sleep: @Sendable (Duration) async throws -> Void

    public init(
      maxRetries: Int = 6, baseDelay: Duration = .seconds(2), maxDelay: Duration = .seconds(60),
      sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
      self.maxRetries = maxRetries
      self.baseDelay = baseDelay
      self.maxDelay = maxDelay
      self.sleep = sleep
    }

    func delay(beforeRetry retry: Int) -> Duration {
      min(baseDelay * (1 << (retry - 1)), maxDelay)
    }
  }

  /// A Flex reply is slow: the longest a request may take, in seconds.
  static let flexTimeout: TimeInterval = 900

  private let inner: any HTTPTransport
  private let ledger: CostLedger
  private let flex: Bool
  private let transcriptions: TranscriptionMemo?
  private let retry: FlexRetry

  public init(
    inner: any HTTPTransport, ledger: CostLedger, flex: Bool = true,
    reuseTranscriptions: Bool = true, retry: FlexRetry = FlexRetry()
  ) {
    self.inner = inner
    self.ledger = ledger
    self.flex = flex
    self.transcriptions = reuseTranscriptions ? TranscriptionMemo() : nil
    self.retry = retry
  }

  public func send(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    switch request.url?.lastPathComponent {
    case "responses": try await sendResponses(request, for: noteID)
    case "transcriptions": try await sendTranscription(request, for: noteID)
    default: try await inner.send(request, for: noteID)
    }
  }

  // MARK: - Responses

  private func sendResponses(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    guard let body = request.httpBody,
      var object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
      let model = object["model"] as? String
    else { return try await inner.send(request, for: noteID) }
    var sent = request
    if flex {
      object["service_tier"] = "flex"
      sent.httpBody = try JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
      sent.timeoutInterval = Self.flexTimeout
    }
    var retries = 0
    while true {
      let (data, response) = try await inner.send(sent, for: noteID)
      if (200..<300).contains(response.statusCode) {
        await recordUsage(of: data, model: model)
      } else if flex, response.statusCode == 429, !Self.isOutOfCredit(data),
        retries < retry.maxRetries
      {
        retries += 1
        await ledger.recordFlexRetry()
        try await retry.sleep(retry.delay(beforeRetry: retries))
        continue
      }
      return (data, response)
    }
  }

  /// A 429 that waiting does not cure: the account is out of credit or has
  /// reached its spend limit.
  static func isOutOfCredit(_ data: Data) -> Bool {
    let error = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"]
    guard let error = error as? [String: Any] else { return false }
    return ["code", "type"].contains { key in
      guard let value = error[key] as? String else { return false }
      return ["quota", "credit", "spend_limit"].contains { value.contains($0) }
    }
  }

  private struct Reply: Decodable {
    struct Usage: Decodable {
      struct InputDetails: Decodable {
        let cachedTokens: Int?
        let cacheWriteTokens: Int?
      }
      let inputTokens: Int
      let inputTokensDetails: InputDetails?
      let outputTokens: Int
    }
    let serviceTier: String?
    let usage: Usage?
  }

  private func recordUsage(of data: Data, model: String) async {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let reply = try? decoder.decode(Reply.self, from: data), let usage = reply.usage else {
      return
    }
    await ledger.recordText(
      model: model, tier: reply.serviceTier,
      tokens: TokenUsage(
        input: usage.inputTokens, cachedInput: usage.inputTokensDetails?.cachedTokens ?? 0,
        cacheWrite: usage.inputTokensDetails?.cacheWriteTokens ?? 0, output: usage.outputTokens))
  }

  // MARK: - Transcription

  private func sendTranscription(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    guard let transcriptions, let body = request.httpBody else {
      return try await paidTranscription(request, for: noteID)
    }
    let key = sha256Hex([Self.withoutBoundary(body, request)])
    let (reply, reused) = try await transcriptions.reply(for: key) {
      try await paidTranscription(request, for: noteID)
    }
    if reused { await ledger.recordReusedTranscription() }
    return reply
  }

  private func paidTranscription(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await inner.send(request, for: noteID)
    if (200..<300).contains(response.statusCode) {
      await ledger.recordTranscription(seconds: Self.seconds(in: data))
    }
    return (data, response)
  }

  /// `body` with its random multipart boundary replaced, so that the same
  /// form is the same bytes.
  static func withoutBoundary(_ body: Data, _ request: URLRequest) -> Data {
    guard let type = request.value(forHTTPHeaderField: "Content-Type"),
      let boundary = type.components(separatedBy: "boundary=").dropFirst().first, !boundary.isEmpty
    else { return body }
    return body.replacing(Data(boundary.utf8), with: Data("boundary".utf8))
  }

  private static func seconds(in data: Data) -> Double {
    struct Reply: Decodable {
      struct Usage: Decodable { let seconds: Double? }
      let usage: Usage?
    }
    return (try? JSONDecoder().decode(Reply.self, from: data))?.usage?.seconds ?? 0
  }
}

/// The transcriptions a transport has paid for, by the hash of their request.
/// A request in flight is shared, so two runs that ask at once pay once; a
/// failed one is forgotten, so the next asks again.
private actor TranscriptionMemo {
  private var replies: [String: Task<(Data, HTTPURLResponse), Error>] = [:]

  func reply(
    for key: String, paying: @escaping @Sendable () async throws -> (Data, HTTPURLResponse)
  ) async throws -> ((Data, HTTPURLResponse), reused: Bool) {
    if let task = replies[key] { return (try await task.value, true) }
    let task = Task { try await paying() }
    replies[key] = task
    do {
      let reply = try await task.value
      if !(200..<300).contains(reply.1.statusCode) { replies[key] = nil }
      return (reply, false)
    } catch {
      replies[key] = nil
      throw error
    }
  }
}
