import EngineKit
import Foundation

/// Where Eval sends its text-model calls (Eval only: the app always calls
/// OpenAI with the Wearer's key). `opencode-go` is the OpenCode Go plan's
/// OpenAI-compatible endpoint, for when the OpenAI balance is empty. It serves
/// no transcription model, so a run on it replays recorded transcription.
public enum Inference: String, CaseIterable, Codable, Sendable {
  case openai
  case opencodeGo = "opencode-go"

  /// The env file variable that chooses an endpoint when no flag does.
  public static let envName = "EVAL_INFERENCE"

  public struct Unknown: Error, CustomStringConvertible {
    public let value: String
    public var description: String {
      "\(Inference.envName) is \"\(value)\", not one of \(Inference.allCases.map(\.rawValue).joined(separator: ", "))"
    }
  }

  /// The flag's endpoint; else the env file's `EVAL_INFERENCE`; else OpenAI.
  public static func resolve(flag: Inference?, envFile: URL) throws -> Inference {
    if let flag { return flag }
    guard let value = try? Secrets.value(named: envName, envFile: envFile) else { return .openai }
    guard let inference = Inference(rawValue: value) else { throw Unknown(value: value) }
    return inference
  }

  /// The env file variable that holds this endpoint's key.
  public var keyName: String {
    switch self {
    case .openai: "OPENAI_API_KEY"
    case .opencodeGo: "OPENCODE_API_KEY"
    }
  }
}

/// Where the transcript a run extracts from comes from (`--transcription`).
public enum TranscriptionSource: String, CaseIterable, Codable, Sendable {
  /// The Engine transcribes the audio: the only source that measures
  /// transcription, and the only one valid for a transcription decision.
  case live
  /// The transcription the dev cassettes recorded for the Recording.
  case replay
  /// The fixture's reference transcript, written by people: extraction alone
  /// is measured, with no audio heard. Valid on golden for extraction, prompt
  /// and model decisions (ADR-0008).
  case reference
  /// OpenAI's transcription (`gpt-transcribe`, live), whichever Engine writes
  /// the Note: with `--engine apple`, the Apple Engine's extraction on
  /// OpenAI's transcript, so a run splits what transcription costs from what
  /// extraction costs. Dev and templates sets only.
  case openai
}

public enum InferenceError: Error, Equatable, CustomStringConvertible, Sendable {
  /// A request for `gpt-transcribe` went to Go, which does not serve it.
  case transcriptionNotOnGo
  /// A replayed run met a Recording no cassette has a transcription for.
  case noRecordedTranscription

  public var description: String {
    switch self {
    case .transcriptionNotOnGo:
      "OpenCode Go has no transcription model: run with --transcription replay"
    case .noRecordedTranscription:
      "no cassette holds a transcription of this Recording: record it with `eval record` first"
    }
  }
}

/// What a run spent on OpenCode Go, summed from every reply's `usage.opencode`.
/// Go bills a plan allowance, not dollars: the list cost is what the calls
/// would cost at list price.
public struct GoUsage: Hashable, Sendable {
  public var calls = 0
  public var failedCalls = 0
  public var allowance = 0.0
  public var listCost = 0.0
  public var inputTokens = 0
  public var outputTokens = 0
}

/// A transport that sends the engine's OpenAI requests to OpenCode Go
/// instead: the same path under Go's base URL, with the session header Go
/// requires, one id for the whole run. It adds up what Go reports it
/// charged. Go now and then answers a request it serves on another try with
/// a 400 "Request blocked." (`blockedCodes`); the transport sends that
/// request again, up to `attempts` times, so a run does not lose a fixture to
/// it. The Engine's own retry covers rate limits and server errors.
public actor OpenCodeGoTransport: HTTPTransport {
  public static let base = "https://opencode.ai/inference/go/openai/v1/"
  static let openAIBase = "https://api.openai.com/v1/"
  /// How many times a blocked request is sent before its reply is returned.
  public static let attempts = 4

  private let inner: any HTTPTransport
  private let session: String
  private let retryDelay: Duration
  private var spent = GoUsage()

  public init(
    inner: any HTTPTransport = URLSessionTransport(), session: String = UUID().uuidString,
    retryDelay: Duration = .seconds(2)
  ) {
    self.inner = inner
    self.session = session
    self.retryDelay = retryDelay
  }

  public func usage() -> GoUsage { spent }

  public func send(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    guard let url = request.url?.absoluteString, url.hasPrefix(Self.openAIBase) else {
      throw URLError(.unsupportedURL)
    }
    let path = String(url.dropFirst(Self.openAIBase.count))
    guard !path.hasPrefix("audio/") else { throw InferenceError.transcriptionNotOnGo }
    var forwarded = request
    forwarded.url = URL(string: Self.base + path)
    forwarded.setValue(session, forHTTPHeaderField: "x-opencode-session")
    var attempt = 1
    while true {
      let (data, response) = try await inner.send(forwarded, for: noteID)
      spent.calls += 1
      if !(200..<300).contains(response.statusCode) {
        spent.failedCalls += 1
      } else if let reported = Self.reported(in: data) {
        spent.allowance += reported.allowance
        spent.listCost += reported.listCost
        spent.inputTokens += reported.input
        spent.outputTokens += reported.output
      }
      guard Self.isBlocked(response.statusCode, data), attempt < Self.attempts else {
        return (data, response)
      }
      attempt += 1
      try await Task.sleep(for: retryDelay * (attempt - 1))
    }
  }

  private struct ErrorReply: Decodable {
    struct Detail: Decodable { let code: String? }
    let error: Detail
  }

  /// Go's transient refusals: a 400 whose code is `invalid_response` or
  /// `invalid_prompt` ("Request blocked."), which the same request outlasts.
  static let blockedCodes: Set<String> = ["invalid_response", "invalid_prompt"]

  static func isBlocked(_ status: Int, _ data: Data) -> Bool {
    guard status == 400,
      let code = (try? JSONDecoder().decode(ErrorReply.self, from: data))?.error.code
    else { return false }
    return blockedCodes.contains(code)
  }

  private struct Reply: Decodable {
    struct Usage: Decodable {
      struct OpenCode: Decodable {
        struct Tokens: Decodable {
          let input: Int?
          let output: Int?
        }
        let allowance: Double?
        let listCost: Double?
        let tokens: Tokens?
      }
      let opencode: OpenCode?
    }
    let usage: Usage?
  }

  private static func reported(in data: Data) -> (
    allowance: Double, listCost: Double, input: Int, output: Int
  )? {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let go = (try? decoder.decode(Reply.self, from: data))?.usage?.opencode else {
      return nil
    }
    return (go.allowance ?? 0, go.listCost ?? 0, go.tokens?.input ?? 0, go.tokens?.output ?? 0)
  }
}
