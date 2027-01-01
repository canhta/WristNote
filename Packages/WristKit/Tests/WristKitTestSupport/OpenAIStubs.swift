import EngineKit
import Foundation
import NoteKit

/// An HTTP layer that answers each request with the next scripted reply and
/// remembers every request it was sent.
public actor StubTransport: HTTPTransport {
  public enum Reply: Sendable {
    case response(status: Int, body: String)
    case networkFailure
  }

  private var replies: [Reply]
  public private(set) var requests: [URLRequest] = []
  /// The Note each request was made for, in order.
  public private(set) var noteIDs: [UUID] = []

  public init(_ replies: [Reply]) {
    self.replies = replies
  }

  public func send(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    noteIDs.append(noteID)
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

/// Replies shaped like the documented OpenAI responses
/// (developers.openai.com/api/reference: audio transcriptions, responses).
public enum OpenAIReply {
  public static func transcription(_ text: String, seconds: Double = 21) -> StubTransport.Reply {
    let body: [String: Any] = [
      "text": text,
      "languages": [["code": "en"]],
      "usage": ["type": "duration", "seconds": seconds],
    ]
    return .response(status: 200, body: json(body))
  }

  public static func extraction(
    _ note: [String: Any],
    model: String = "gpt-6-luna",
    inputTokens: Int = 900,
    cachedTokens: Int = 100,
    cacheWriteTokens: Int = 0,
    outputTokens: Int = 300,
    commentary: String? = nil
  ) -> StubTransport.Reply {
    func message(_ text: String, phase: String?) -> [String: Any] {
      var message: [String: Any] = [
        "id": "msg_1",
        "type": "message",
        "status": "completed",
        "role": "assistant",
        "content": [["type": "output_text", "annotations": [], "text": text]],
      ]
      if let phase { message["phase"] = phase }
      return message
    }
    // With `commentary`, an intermediate message comes first and the Note is
    // in the message labelled the final answer, as the reference documents.
    let output =
      commentary.map {
        [message($0, phase: "commentary"), message(json(note), phase: "final_answer")]
      }
      ?? [message(json(note), phase: nil)]
    let body: [String: Any] = [
      "id": "resp_1",
      "object": "response",
      "status": "completed",
      "model": model,
      "output": output,
      "usage": [
        "input_tokens": inputTokens,
        "input_tokens_details": [
          "cached_tokens": cachedTokens, "cache_write_tokens": cacheWriteTokens,
        ],
        "output_tokens": outputTokens,
        "output_tokens_details": ["reasoning_tokens": 0],
        "total_tokens": inputTokens + outputTokens,
      ],
    ]
    return .response(status: 200, body: json(body))
  }

  public static func refusal() -> StubTransport.Reply {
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

  public static func incomplete() -> StubTransport.Reply {
    let body: [String: Any] = [
      "id": "resp_1",
      "status": "incomplete",
      "incomplete_details": ["reason": "max_output_tokens"],
      "output": [],
      "usage": ["input_tokens": 10, "output_tokens": 5, "total_tokens": 15],
    ]
    return .response(status: 200, body: json(body))
  }

  public static func error(status: Int, code: String?, param: String? = nil) -> StubTransport.Reply
  {
    var error: [String: Any] = [
      "message": "Something went wrong.", "type": "invalid_request_error",
    ]
    error["code"] = code ?? NSNull()
    error["param"] = param ?? NSNull()
    return .response(status: status, body: json(["error": error]))
  }

  /// A memo Note as the extraction model returns it under the Note schema.
  public static var memoNote: [String: Any] {
    [
      "title": "Deck for Lan",
      "oneLiner": "Send Lan the revised deck by Friday; Minh wants the budget.",
      "mode": "memo",
      "flags": [],
      "items": [
        [
          "kind": "commitment",
          "text": "Send Lan the revised deck by Friday.",
          "wristText": "Send Lan the revised deck",
          "toDoTitle": "",
          "toDoDetails": "",
          "urgent": false,
          "owner": ["kind": "me", "name": NSNull()],
          "due": spokenDate("weekday", weekday: "friday", weeksAhead: 0),
          "confidence": 0.9,
          "segmentIDs": [0],
          "quote": "Send Lan the revised deck",
        ],
        [
          "kind": "ask",
          "text": "Minh asked for the budget numbers.",
          "wristText": "Budget numbers for Minh",
          "toDoTitle": "",
          "toDoDetails": "",
          "urgent": false,
          "owner": ["kind": "named", "name": "Minh"],
          "due": spokenDate("none"),
          "confidence": 0.7,
          "segmentIDs": [0],
          "quote": "Minh wants the budget",
        ],
      ],
    ]
  }

  /// A due date under the Note schema: every field present, unused ones null.
  public static func spokenDate(
    _ kind: String,
    year: Int? = nil,
    month: Int? = nil,
    day: Int? = nil,
    days: Int? = nil,
    weekday: String? = nil,
    weeksAhead: Int? = nil,
    hour: Int? = nil,
    minute: Int? = nil
  ) -> [String: Any] {
    [
      "kind": kind,
      "year": year ?? NSNull(),
      "month": month ?? NSNull(),
      "day": day ?? NSNull(),
      "days": days ?? NSNull(),
      "weekday": weekday ?? NSNull(),
      "weeksAhead": weeksAhead ?? NSNull(),
      "hour": hour ?? NSNull(),
      "minute": minute ?? NSNull(),
    ]
  }

  public static func json(_ object: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    else { return "{}" }
    return String(decoding: data, as: UTF8.self)
  }
}
