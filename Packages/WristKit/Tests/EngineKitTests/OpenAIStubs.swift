import Foundation
import NoteKit

@testable import EngineKit

/// An HTTP layer that answers each request with the next scripted reply and
/// remembers every request it was sent.
actor StubTransport: HTTPTransport {
  enum Reply {
    case response(status: Int, body: String)
    case networkFailure
  }

  private var replies: [Reply]
  private(set) var requests: [URLRequest] = []

  init(_ replies: [Reply]) {
    self.replies = replies
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    guard !replies.isEmpty else { throw URLError(.resourceUnavailable) }
    switch replies.removeFirst() {
    case .networkFailure:
      throw URLError(.networkConnectionLost)
    case .response(let status, let body):
      let response = HTTPURLResponse(
        url: request.url ?? URL(fileURLWithPath: "/"),
        statusCode: status,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
      )
      guard let response else { throw URLError(.badServerResponse) }
      return (Data(body.utf8), response)
    }
  }
}

/// Records the delays the retry policy asked to wait instead of waiting.
actor SleepRecorder {
  private(set) var delays: [Duration] = []

  func sleep(_ delay: Duration) {
    delays.append(delay)
  }
}

/// Replies shaped like the documented OpenAI responses
/// (developers.openai.com/api/reference: audio transcriptions, responses).
enum OpenAIReply {
  static func transcription(_ text: String, seconds: Double = 21) -> StubTransport.Reply {
    let body: [String: Any] = [
      "text": text,
      "languages": [["code": "en"]],
      "usage": ["type": "duration", "seconds": seconds],
    ]
    return .response(status: 200, body: json(body))
  }

  static func extraction(
    _ note: [String: Any],
    model: String = "gpt-5.4-mini",
    inputTokens: Int = 900,
    cachedTokens: Int = 100,
    outputTokens: Int = 300
  ) -> StubTransport.Reply {
    let body: [String: Any] = [
      "id": "resp_1",
      "object": "response",
      "status": "completed",
      "model": model,
      "output": [
        [
          "id": "msg_1",
          "type": "message",
          "status": "completed",
          "role": "assistant",
          "content": [["type": "output_text", "annotations": [], "text": json(note)]],
        ]
      ],
      "usage": [
        "input_tokens": inputTokens,
        "input_tokens_details": ["cached_tokens": cachedTokens],
        "output_tokens": outputTokens,
        "output_tokens_details": ["reasoning_tokens": 0],
        "total_tokens": inputTokens + outputTokens,
      ],
    ]
    return .response(status: 200, body: json(body))
  }

  static func refusal() -> StubTransport.Reply {
    let body: [String: Any] = [
      "id": "resp_1",
      "status": "completed",
      "output": [
        [
          "type": "message",
          "role": "assistant",
          "content": [["type": "refusal", "refusal": "I can't help with that."]],
        ]
      ],
      "usage": ["input_tokens": 10, "output_tokens": 5, "total_tokens": 15],
    ]
    return .response(status: 200, body: json(body))
  }

  static func incomplete() -> StubTransport.Reply {
    let body: [String: Any] = [
      "id": "resp_1",
      "status": "incomplete",
      "incomplete_details": ["reason": "max_output_tokens"],
      "output": [],
      "usage": ["input_tokens": 10, "output_tokens": 5, "total_tokens": 15],
    ]
    return .response(status: 200, body: json(body))
  }

  static func error(status: Int, code: String?, param: String? = nil) -> StubTransport.Reply {
    var error: [String: Any] = [
      "message": "Something went wrong.", "type": "invalid_request_error",
    ]
    error["code"] = code ?? NSNull()
    error["param"] = param ?? NSNull()
    return .response(status: status, body: json(["error": error]))
  }

  /// A memo Note as the extraction model returns it under the Note schema.
  static var memoNote: [String: Any] {
    [
      "title": "Deck for Lan",
      "oneLiner": "Send Lan the revised deck by Friday; Minh wants the budget.",
      "mode": "memo",
      "items": [
        [
          "kind": "commitment",
          "text": "Send Lan the revised deck by Friday.",
          "wristText": "Send Lan the revised deck",
          "owner": ["kind": "me", "name": NSNull()],
          "due": "2026-12-18",
          "confidence": 0.9,
          "segmentIDs": [0],
        ],
        [
          "kind": "ask",
          "text": "Minh asked for the budget numbers.",
          "wristText": "Budget numbers for Minh",
          "owner": ["kind": "named", "name": "Minh"],
          "due": NSNull(),
          "confidence": 0.7,
          "segmentIDs": [0],
        ],
      ],
    ]
  }

  static func json(_ object: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    else { return "{}" }
    return String(decoding: data, as: UTF8.self)
  }
}

enum EngineFixture {
  /// A small file standing in for the reassembled Recording audio.
  static func audioFile() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appending(path: "engine-\(UUID().uuidString).m4a")
    try Data("fake-aac-bytes".utf8).write(to: url)
    return url
  }

  static func input(audio: URL, vocabulary: [String] = ["Lan", "Minh"]) -> EngineInput {
    EngineInput(
      noteID: UUID(),
      audio: audio,
      durationMilliseconds: 21_000,
      mode: .memo,
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600),  // 2026-12-14 09:00 +07:00, a Monday
      timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt,
      vocabulary: vocabulary
    )
  }
}

extension URLRequest {
  /// The body as text, for asserting on multipart form fields.
  var bodyText: String {
    String(decoding: httpBody ?? Data(), as: UTF8.self)
  }

  /// The JSON body as a dictionary.
  var jsonBody: [String: Any] {
    guard let data = httpBody,
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    return object
  }

  /// The values of one multipart form field, in order.
  func formValues(_ name: String) -> [String] {
    bodyText.components(separatedBy: "name=\"\(name)\"\r\n\r\n").dropFirst().map {
      $0.components(separatedBy: "\r\n--").first ?? ""
    }
  }
}
