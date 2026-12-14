import Foundation
import NoteKit

/// The Engine that uses OpenAI with the Wearer's own key: `gpt-transcribe` for
/// the Recording audio, then a text model through the Responses API with
/// JSON-schema structured output for the Note. Request shapes follow
/// docs/research/openai-audio-models.md and the OpenAI API reference.
public struct OpenAIEngine: Engine {
  /// The language hints sent with every transcription (ISO 639-1).
  public static let languages = ["en", "vi"]
  /// The most keywords one transcription request carries.
  static let keywordLimit = 50
  /// Recordings this long or shorter take the memo route when Mode is auto.
  static let memoRouteLimitMilliseconds = 120_000

  private static let baseURL = URL(string: "https://api.openai.com/v1/")

  private let apiKey: String
  private let configuration: ModelConfiguration
  private let transport: any HTTPTransport
  private let retryPolicy: RetryPolicy

  public init(
    apiKey: String,
    configuration: ModelConfiguration = .current,
    transport: any HTTPTransport = URLSessionTransport(),
    retryPolicy: RetryPolicy = .standard
  ) {
    self.apiKey = apiKey
    self.configuration = configuration
    self.transport = transport
    self.retryPolicy = retryPolicy
  }

  public func makeNote(from input: EngineInput) async throws -> EngineResult {
    guard let extractionModel = extractionModel(for: input) else {
      throw EngineError.noExtractionModel
    }
    let transcript = try await transcribe(input)
    let segment = Segment(
      id: 0,
      startMilliseconds: 0,
      durationMilliseconds: input.durationMilliseconds,
      text: transcript.text
    )
    let extraction = try await extract(from: [segment], input: input, model: extractionModel)
    return EngineResult(
      draft: extraction.draft,
      usage: Usage(
        audioSeconds: transcript.audioSeconds,
        tokensByModel: [extractionModel.id: extraction.tokens]
      )
    )
  }

  // MARK: - Route

  private func extractionModel(for input: EngineInput) -> ModelConfiguration.TextModel? {
    switch input.mode {
    case .memo:
      configuration.memoExtraction
    case .auto where input.durationMilliseconds <= Self.memoRouteLimitMilliseconds:
      configuration.memoExtraction
    case .meeting, .lecture, .auto:
      configuration.longExtraction
    }
  }

  // MARK: - Transcription

  private struct Transcript {
    let text: String
    let audioSeconds: Double
  }

  private struct TranscriptionReply: Decodable {
    struct Usage: Decodable {
      let type: String
      let seconds: Double?
    }
    let text: String
    let usage: Usage?
  }

  private func transcribe(_ input: EngineInput) async throws -> Transcript {
    let audio = try Data(contentsOf: input.audio)
    var form = MultipartForm()
    form.addField("model", configuration.transcription.id)
    for language in Self.languages {
      form.addField("languages[]", language)
    }
    for keyword in Self.keywords(from: input.vocabulary) {
      form.addField("keywords[]", keyword)
    }
    form.addField("prompt", Self.transcriptionPrompt)
    form.addField("response_format", "json")
    form.addFile("file", fileName: "audio.m4a", contentType: "audio/mp4", data: audio)

    var request = try makeRequest(path: "audio/transcriptions")
    request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
    request.httpBody = form.body

    let data = try await send(request)
    guard let reply = try? JSONDecoder().decode(TranscriptionReply.self, from: data) else {
      throw EngineError.malformedResponse
    }
    let seconds =
      reply.usage?.type == "duration"
      ? reply.usage?.seconds : nil
    return Transcript(
      text: reply.text,
      audioSeconds: seconds ?? Double(input.durationMilliseconds) / 1000
    )
  }

  /// Context for the transcription model. Keeps to plain text on one line.
  static let transcriptionPrompt =
    "A personal voice note recorded on a watch. Speech may be English, Vietnamese-accented English, or Vietnamese mixed with English. Keep names and product terms as spoken."

  /// The vocabulary as the API accepts keywords: one line each, no angle
  /// brackets, no duplicates, at most `keywordLimit`.
  static func keywords(from vocabulary: [String]) -> [String] {
    var seen = Set<String>()
    var keywords: [String] = []
    for term in vocabulary {
      let cleaned = term.components(separatedBy: .newlines).joined(separator: " ")
        .filter { $0 != "<" && $0 != ">" }
        .trimmingCharacters(in: .whitespaces)
      guard !cleaned.isEmpty, seen.insert(cleaned.lowercased()).inserted else { continue }
      keywords.append(cleaned)
      if keywords.count == keywordLimit { break }
    }
    return keywords
  }

  // MARK: - Extraction

  private struct Extraction {
    let draft: NoteDraft
    let tokens: TokenUsage
  }

  private struct ResponsesReply: Decodable {
    struct Output: Decodable {
      let type: String
      let content: [Content]?
    }
    struct Content: Decodable {
      let type: String
      let text: String?
    }
    struct IncompleteDetails: Decodable {
      let reason: String?
    }
    struct Usage: Decodable {
      struct InputDetails: Decodable {
        let cachedTokens: Int?
      }
      let inputTokens: Int
      let inputTokensDetails: InputDetails?
      let outputTokens: Int
    }
    let status: String?
    let incompleteDetails: IncompleteDetails?
    let output: [Output]
    let usage: Usage?
  }

  private func extract(
    from segments: [Segment],
    input: EngineInput,
    model: ModelConfiguration.TextModel
  ) async throws -> Extraction {
    let body: [String: Any] = [
      "model": model.id,
      "instructions": NoteSchema.instructions,
      "input": NoteSchema.userMessage(segments: segments, input: input),
      "store": false,
      "text": [
        "format": [
          "type": "json_schema",
          "name": "note",
          "strict": true,
          "schema": NoteSchema.jsonSchema,
        ]
      ],
    ]
    var request = try makeRequest(path: "responses")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    let data = try await send(request)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let reply = try? decoder.decode(ResponsesReply.self, from: data) else {
      throw EngineError.malformedResponse
    }
    if reply.status == "incomplete" {
      throw EngineError.incomplete(reason: reply.incompleteDetails?.reason)
    }
    let contents = reply.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
    if contents.contains(where: { $0.type == "refusal" }) {
      throw EngineError.refused
    }
    guard let text = contents.first(where: { $0.type == "output_text" })?.text,
      let note = try? JSONDecoder().decode(NoteSchema.Note.self, from: Data(text.utf8)),
      let usage = reply.usage
    else {
      throw EngineError.malformedResponse
    }
    return Extraction(
      draft: note.draft(segments: segments, timeZone: input.timeZone),
      tokens: TokenUsage(
        input: usage.inputTokens,
        cachedInput: usage.inputTokensDetails?.cachedTokens ?? 0,
        output: usage.outputTokens
      )
    )
  }

  // MARK: - HTTP

  private func makeRequest(path: String) throws -> URLRequest {
    guard let url = URL(string: path, relativeTo: Self.baseURL)?.absoluteURL else {
      throw EngineError.malformedResponse
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    return request
  }

  /// Sends `request`, retrying retryable failures, and returns the body of a
  /// 2xx reply. Every other outcome becomes an `EngineError`.
  private func send(_ request: URLRequest) async throws -> Data {
    var retry = 0
    while true {
      let error: EngineError
      do {
        let (data, response) = try await transport.send(request)
        if (200..<300).contains(response.statusCode) { return data }
        error = Self.error(status: response.statusCode, body: data)
      } catch is URLError {
        error = .network
      }
      guard error.isRetryable, retry < retryPolicy.maxRetries else { throw error }
      retry += 1
      try await retryPolicy.sleep(retryPolicy.delay(beforeRetry: retry))
    }
  }

  private struct ErrorReply: Decodable {
    struct Detail: Decodable {
      let code: String?
      let param: String?
    }
    let error: Detail
  }

  static func error(status: Int, body: Data) -> EngineError {
    let detail = (try? JSONDecoder().decode(ErrorReply.self, from: body))?.error
    switch status {
    case 401:
      return .invalidKey
    case 429 where detail?.code == "insufficient_quota":
      return .quotaExceeded
    case 429:
      return .rateLimited
    case 408, 409, 500...599:
      return .serviceUnavailable(status: status)
    default:
      return .rejected(status: status, code: detail?.code, param: detail?.param)
    }
  }
}

/// A multipart/form-data body.
private struct MultipartForm {
  private let boundary = "WristNote-\(UUID().uuidString)"
  private var parts = Data()

  var body: Data { parts + Data("--\(boundary)--\r\n".utf8) }

  var contentType: String { "multipart/form-data; boundary=\(boundary)" }

  mutating func addField(_ name: String, _ value: String) {
    parts.append(Data("--\(boundary)\r\n".utf8))
    parts.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
    parts.append(Data("\(value)\r\n".utf8))
  }

  mutating func addFile(_ name: String, fileName: String, contentType: String, data: Data) {
    parts.append(Data("--\(boundary)\r\n".utf8))
    parts.append(
      Data(
        "Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(fileName)\"\r\n".utf8))
    parts.append(Data("Content-Type: \(contentType)\r\n\r\n".utf8))
    parts.append(data)
    parts.append(Data("\r\n".utf8))
  }
}
