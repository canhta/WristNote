import EngineKit
import Foundation

/// The transport Eval's OpenAI calls go through (the app's Engine is not
/// changed: its requests are rewritten here). Every Responses call is sent on
/// Flex, at half of Standard, laid out for the prompt cache, and every reply's
/// `usage` goes to the ledger. Live transcription is served from the disk
/// cache when the same audio and options were transcribed before.
///
/// - Flex: `service_tier: "flex"`; a `429 Resource Unavailable`, which is
///   not charged, is sent again with a growing wait and counted
///   (developers.openai.com/api/docs/guides/flex-processing).
/// - Cache: the instructions come first, as a developer message that ends in
///   an explicit cache breakpoint, and the variable input follows and is
///   never written to the cache. `prompt_cache_key` is stable per instructions.
///   Only models with `explicitCaching` take this layout
///   (developers.openai.com/api/docs/guides/prompt-caching).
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
  private let cache: DiskCache
  private let explicitCaching: Set<String>
  private let retry: FlexRetry

  public init(
    inner: any HTTPTransport, ledger: CostLedger, cache: DiskCache,
    explicitCaching: Set<String> = Set(
      ModelConfiguration.extractionCandidates.filter(\.explicitCaching).map(\.id)),
    retry: FlexRetry = FlexRetry()
  ) {
    self.inner = inner
    self.ledger = ledger
    self.cache = cache
    self.explicitCaching = explicitCaching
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
      let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
      let model = object["model"] as? String
    else { return try await inner.send(request, for: noteID) }
    var tuned = request
    tuned.httpBody = try JSONSerialization.data(
      withJSONObject: tunedBody(object, model: model), options: .sortedKeys)
    tuned.timeoutInterval = Self.flexTimeout
    var retries = 0
    while true {
      let (data, response) = try await inner.send(tuned, for: noteID)
      if (200..<300).contains(response.statusCode) {
        await recordUsage(of: data, model: model)
      } else if response.statusCode == 429, !Self.isOutOfCredit(data), retries < retry.maxRetries {
        retries += 1
        await ledger.recordFlexRetry()
        try await retry.sleep(retry.delay(beforeRetry: retries))
        continue
      }
      return (data, response)
    }
  }

  func tunedBody(_ object: [String: Any], model: String) -> [String: Any] {
    var body = object
    body["service_tier"] = "flex"
    guard let instructions = object["instructions"] as? String else { return body }
    body["prompt_cache_key"] = "eval-" + DiskCache.digest([instructions]).prefix(16)
    guard explicitCaching.contains(model), let input = object["input"] as? String else {
      return body
    }
    body["instructions"] = nil
    body["prompt_cache_options"] = ["mode": "explicit"]
    body["input"] = [
      [
        "role": "developer",
        "content": [
          [
            "type": "input_text", "text": instructions,
            "prompt_cache_breakpoint": ["mode": "explicit"],
          ] as [String: Any]
        ],
      ] as [String: Any],
      ["role": "user", "content": input],
    ]
    return body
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
      model: model, tier: reply.serviceTier, input: usage.inputTokens,
      cached: usage.inputTokensDetails?.cachedTokens ?? 0,
      written: usage.inputTokensDetails?.cacheWriteTokens ?? 0, output: usage.outputTokens)
  }

  // MARK: - Transcription

  private func sendTranscription(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    guard let body = request.httpBody, let url = request.url else {
      return try await inner.send(request, for: noteID)
    }
    let key = DiskCache.digest([Self.withoutBoundary(body, request), Data(url.path.utf8)])
    if let reply = cache.read(key, in: "transcription"),
      let response = HTTPURLResponse(
        url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    {
      await ledger.recordReusedTranscription()
      return (reply, response)
    }
    let (data, response) = try await inner.send(request, for: noteID)
    if (200..<300).contains(response.statusCode) {
      cache.write(data, key: key, in: "transcription")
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
