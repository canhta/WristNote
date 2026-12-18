import EngineKit
import Foundation
import NoteKit
import TestScratch
import Testing

@testable import EvalKit

/// Replies from a script, and keeps what it was sent.
private actor ScriptedTransport: HTTPTransport {
  private var replies: [(Int, String)]
  private(set) var requests: [URLRequest] = []

  init(_ replies: [(Int, String)]) { self.replies = replies }

  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    let (status, body) = replies.isEmpty ? (200, "{}") : replies.removeFirst()
    let url = try #require(request.url)
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (Data(body.utf8), response)
  }
}

private actor Sleeps {
  private(set) var delays: [Duration] = []
  func record(_ delay: Duration) { delays.append(delay) }
}

private func responsesRequest(
  model: String = "gpt-6-luna", instructions: String = "Write the Note.", input: String = "Hi"
) throws -> URLRequest {
  var request = URLRequest(url: try #require(URL(string: "https://api.openai.com/v1/responses")))
  request.httpMethod = "POST"
  let body: [String: Any] = [
    "model": model, "instructions": instructions, "input": input, "store": false,
    "reasoning": ["effort": "none"],
    "text": ["format": ["type": "json_schema", "name": "note", "strict": true]],
  ]
  request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
  return request
}

private func transcriptionRequest(audio: String, boundary: String = UUID().uuidString) throws
  -> URLRequest
{
  var request = URLRequest(
    url: try #require(URL(string: "https://api.openai.com/v1/audio/transcriptions")))
  request.httpMethod = "POST"
  request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
  request.httpBody = Data(
    """
    --\(boundary)\r
    Content-Disposition: form-data; name="model"\r
    \r
    gpt-transcribe\r
    --\(boundary)\r
    Content-Disposition: form-data; name="file"; filename="segment-0.m4a"\r
    \r
    \(audio)\r
    --\(boundary)--\r

    """.utf8)
  return request
}

private func usageReply(
  tier: String = "flex", input: Int = 1000, cached: Int = 0, written: Int = 0, output: Int = 100
) -> String {
  """
  {"status":"completed","service_tier":"\(tier)","output":[],"usage":{"input_tokens":\(input),
  "input_tokens_details":{"cached_tokens":\(cached),"cache_write_tokens":\(written)},
  "output_tokens":\(output)}}
  """
}

private func json(_ request: URLRequest) throws -> [String: Any] {
  let body = try #require(request.httpBody)
  return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
}

private func makeTransport(
  _ inner: ScriptedTransport, ledger: CostLedger = CostLedger(), flex: Bool = true,
  reuseTranscriptions: Bool = true,
  retry: CostSavingTransport.FlexRetry = .init(sleep: { _ in })
) -> CostSavingTransport {
  CostSavingTransport(
    inner: inner, ledger: ledger, flex: flex, reuseTranscriptions: reuseTranscriptions,
    retry: retry)
}

@Suite struct CostSavingTransportTests {
  @Test func everyResponsesCallIsSentOnFlexAndKeepsItsOtherSettings() async throws {
    let inner = ScriptedTransport([(200, usageReply())])

    _ = try await makeTransport(inner).send(
      try responsesRequest(model: "gpt-5.4-mini"), for: UUID())

    let request = try #require(await inner.requests.first)
    let sent = try json(request)
    #expect(sent["service_tier"] as? String == "flex")
    #expect(sent["model"] as? String == "gpt-5.4-mini")
    #expect(sent["store"] as? Bool == false)
    #expect((sent["reasoning"] as? [String: Any])?["effort"] as? String == "none")
    #expect(sent["instructions"] as? String == "Write the Note.")
    #expect(sent["input"] as? String == "Hi")
    #expect(request.timeoutInterval == CostSavingTransport.flexTimeout)
  }

  @Test func aStandardRunSendsTheRequestAsItIs() async throws {
    let original = try responsesRequest()
    let inner = ScriptedTransport([(200, usageReply(tier: "default"))])

    _ = try await makeTransport(inner, flex: false).send(original, for: UUID())

    let sent = try #require(await inner.requests.first)
    #expect(sent.httpBody == original.httpBody)
    #expect(try json(sent)["service_tier"] == nil)
  }

  @Test func aFlexRequestWithNoCapacityIsSentAgainWithGrowingWaitsAndCounted() async throws {
    let unavailable = #"{"error":{"code":"resource_unavailable","message":"Resource unavailable"}}"#
    let inner = ScriptedTransport([(429, unavailable), (429, unavailable), (200, usageReply())])
    let sleeps = Sleeps()
    let ledger = CostLedger()
    let transport = makeTransport(
      inner, ledger: ledger,
      retry: .init(
        baseDelay: .seconds(2), maxDelay: .seconds(60), sleep: { await sleeps.record($0) })
    )

    let (_, response) = try await transport.send(try responsesRequest(), for: UUID())

    #expect(response.statusCode == 200)
    #expect(await inner.requests.count == 3)
    #expect(await sleeps.delays == [.seconds(2), .seconds(4)])
    #expect(await ledger.summary().flexRetries == 2)
  }

  @Test func theLastRefusalIsReturnedWhenCapacityNeverComes() async throws {
    let unavailable = #"{"error":{"code":"resource_unavailable"}}"#
    let inner = ScriptedTransport(Array(repeating: (429, unavailable), count: 20))
    let ledger = CostLedger()
    let transport = makeTransport(
      inner, ledger: ledger, retry: .init(maxRetries: 3, sleep: { _ in }))

    let (_, response) = try await transport.send(try responsesRequest(), for: UUID())

    #expect(response.statusCode == 429)
    #expect(await inner.requests.count == 4)
    #expect(await ledger.summary().flexRetries == 3)
  }

  @Test func aSpendLimitIsNotWaitedOut() async throws {
    let inner = ScriptedTransport([(429, #"{"error":{"code":"api_key_spend_limit_exceeded"}}"#)])

    let (_, response) = try await makeTransport(inner).send(try responsesRequest(), for: UUID())

    #expect(response.statusCode == 429)
    #expect(await inner.requests.count == 1)
  }

  @Test func theLedgerPricesFlexAndCacheReadsAndWritesAgainstStandard() async throws {
    // gpt-6-luna Standard: $0.10 input, $0.01 cached, $0.125 write, $0.50 output per 1M.
    let inner = ScriptedTransport([
      (
        200,
        usageReply(
          tier: "flex", input: 1_000_000, cached: 600_000, written: 100_000, output: 200_000)
      )
    ])
    let ledger = CostLedger()

    _ = try await makeTransport(inner, ledger: ledger).send(try responsesRequest(), for: UUID())

    let summary = await ledger.summary()
    // 0.3M x 0.10 + 0.6M x 0.01 + 0.1M x 0.125 + 0.2M x 0.50 = 0.1485 at Standard; Flex halves it.
    #expect(summary.standard == Decimal(string: "0.1485"))
    #expect(summary.paid == Decimal(string: "0.07425"))
    #expect(summary.cachedShare == 0.6)
    #expect(summary.flexCalls == 1)
    #expect(summary.textCalls == 1)
  }

  @Test func aCallServedOnStandardIsNotHalved() async throws {
    let inner = ScriptedTransport([
      (200, usageReply(tier: "default", input: 1_000_000, cached: 0, written: 0, output: 0))
    ])
    let ledger = CostLedger()

    _ = try await makeTransport(inner, ledger: ledger).send(try responsesRequest(), for: UUID())

    let summary = await ledger.summary()
    #expect(summary.paid == Decimal(string: "0.1"))
    #expect(summary.flexCalls == 0)
  }

  @Test func theSameAudioIsTranscribedOnceWhateverTheBoundary() async throws {
    let reply = #"{"text":"hello","usage":{"type":"duration","seconds":18}}"#
    let inner = ScriptedTransport([(200, reply), (200, #"{"text":"changed"}"#)])
    let ledger = CostLedger()
    let transport = makeTransport(inner, ledger: ledger)

    let (first, _) = try await transport.send(try transcriptionRequest(audio: "AAA"), for: UUID())
    let (second, response) = try await transport.send(
      try transcriptionRequest(audio: "AAA"), for: UUID())
    let (other, _) = try await transport.send(try transcriptionRequest(audio: "BBB"), for: UUID())

    #expect(first == second)
    #expect(response.statusCode == 200)
    #expect(String(decoding: other, as: UTF8.self) == #"{"text":"changed"}"#)
    #expect(await inner.requests.count == 2)
    let summary = await ledger.summary()
    #expect(summary.reusedTranscriptions == 1)
    #expect(summary.transcriptionCalls == 2)
    #expect(summary.audioSeconds == 18)
  }

  @Test func aFreshRunPaysForEveryTranscription() async throws {
    let inner = ScriptedTransport([(200, #"{"text":"one"}"#), (200, #"{"text":"two"}"#)])
    let transport = makeTransport(inner, reuseTranscriptions: false)

    let (first, _) = try await transport.send(try transcriptionRequest(audio: "AAA"), for: UUID())
    let (second, _) = try await transport.send(try transcriptionRequest(audio: "AAA"), for: UUID())

    #expect(first != second)
    #expect(await inner.requests.count == 2)
  }

  @Test func transcriptionsAskedForAtOnceArePaidOnce() async throws {
    let inner = ScriptedTransport([(200, #"{"text":"one"}"#), (200, #"{"text":"two"}"#)])
    let transport = makeTransport(inner)

    async let first = transport.send(try transcriptionRequest(audio: "AAA"), for: UUID())
    async let second = transport.send(try transcriptionRequest(audio: "AAA"), for: UUID())
    let replies = try await [first.0, second.0]

    #expect(replies[0] == replies[1])
    #expect(await inner.requests.count == 1)
  }

  @Test func aFailedTranscriptionIsNotKept() async throws {
    let inner = ScriptedTransport([(500, "{}"), (200, #"{"text":"ok"}"#)])
    let transport = makeTransport(inner)

    _ = try await transport.send(try transcriptionRequest(audio: "AAA"), for: UUID())
    let (data, response) = try await transport.send(
      try transcriptionRequest(audio: "AAA"), for: UUID())

    #expect(response.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self) == #"{"text":"ok"}"#)
    #expect(await inner.requests.count == 2)
  }

  @Test func theSummaryLinesNameTheCostFirstAndWhatSavedIt() async throws {
    let inner = ScriptedTransport([
      (200, usageReply(input: 2000, cached: 1000, written: 0, output: 50))
    ])
    let ledger = CostLedger()
    _ = try await makeTransport(inner, ledger: ledger).send(try responsesRequest(), for: UUID())

    let lines = await ledger.summary().lines()

    #expect(lines[0].hasPrefix("OpenAI cost"))
    #expect(lines[0].contains("paid") && lines[0].contains("Standard"))
    #expect(lines.contains { $0.contains("50.0% of 2000 input tokens") })
    #expect(lines.contains { $0.contains("gpt-6-luna: 1 calls") })
  }
}

@Suite struct VerdictCacheTests {
  private func verdictReply(pass: Bool) -> String {
    let text = #"{\"reason\":\"same\",\"pass\":\#(pass)}"#
    return """
      {"status":"completed","service_tier":"flex","output":[{"type":"message","content":[
      {"type":"output_text","text":"\(text)"}]}],
      "usage":{"input_tokens":10,"input_tokens_details":{"cached_tokens":0},"output_tokens":5}}
      """
  }

  private func judge(
    _ inner: ScriptedTransport, cache: VerdictCache, coin: Bool, ledger: CostLedger
  ) -> OpenAIJudge {
    let transport = CostSavingTransport(
      inner: inner, ledger: ledger, retry: .init(sleep: { _ in }))
    return OpenAIJudge(
      engine: OpenAIEngine(apiKey: "k", transport: transport),
      reasoningEffort: .off, cache: cache, coin: { coin })
  }

  @Test func aPairJudgedBeforeIsNotPaidAgainWhicheverOrderItIsShownInOrByWhichJudge() async throws {
    let inner = ScriptedTransport([(200, verdictReply(pass: true))])
    let ledger = CostLedger()
    let cache = VerdictCache(ledger: ledger)
    let first = try await judge(inner, cache: cache, coin: true, ledger: ledger)
      .sameItem(gold: "Call Lan", predicted: "Phone Lan")

    let again = try await judge(inner, cache: cache, coin: false, ledger: ledger)
      .sameItem(gold: "Call Lan", predicted: "Phone Lan")

    #expect(first == again)
    #expect(again.pass)
    #expect(await inner.requests.count == 1)
    let summary = await ledger.summary()
    #expect(summary.reusedVerdicts == 1)
    #expect(summary.paidVerdicts == 1)
    #expect(summary.verdictHitRate == 0.5)
  }

  @Test func aDifferentPairIsJudgedAgain() async throws {
    let inner = ScriptedTransport([
      (200, verdictReply(pass: true)), (200, verdictReply(pass: false)),
    ])
    let ledger = CostLedger()
    let cache = VerdictCache(ledger: ledger)
    _ = try await judge(inner, cache: cache, coin: true, ledger: ledger)
      .sameItem(gold: "Call Lan", predicted: "Phone Lan")

    let other = try await judge(inner, cache: cache, coin: true, ledger: ledger)
      .sameItem(gold: "Call Lan", predicted: "Call Minh")

    #expect(!other.pass)
    #expect(await inner.requests.count == 2)
  }

  @Test func theVerdictsOfAnEarlierRunAreReadFromDiskUnlessTheRunIsFresh() async throws {
    let directory = TestScratch.path("verdicts")
    let inner = ScriptedTransport([
      (200, verdictReply(pass: true)), (200, verdictReply(pass: false)),
    ])
    let ledger = CostLedger()
    _ = try await judge(
      inner, cache: VerdictCache(ledger: ledger, directory: directory), coin: true, ledger: ledger
    ).sameItem(gold: "Call Lan", predicted: "Phone Lan")

    let later = try await judge(
      inner, cache: VerdictCache(ledger: ledger, directory: directory), coin: false, ledger: ledger
    ).sameItem(gold: "Call Lan", predicted: "Phone Lan")
    let fresh = try await judge(
      inner, cache: VerdictCache(ledger: ledger, directory: directory, fresh: true), coin: true,
      ledger: ledger
    ).sameItem(gold: "Call Lan", predicted: "Phone Lan")

    #expect(later.pass)
    #expect(!fresh.pass)
    #expect(await inner.requests.count == 2)
  }

  @Test func withNoDirectoryNothingIsWrittenToDisk() async throws {
    let inner = ScriptedTransport([
      (200, verdictReply(pass: true)), (200, verdictReply(pass: true)),
    ])
    let ledger = CostLedger()
    _ = try await judge(inner, cache: VerdictCache(ledger: ledger), coin: true, ledger: ledger)
      .sameItem(gold: "Call Lan", predicted: "Phone Lan")

    _ = try await judge(inner, cache: VerdictCache(ledger: ledger), coin: true, ledger: ledger)
      .sameItem(gold: "Call Lan", predicted: "Phone Lan")

    #expect(await inner.requests.count == 2)
  }
}
