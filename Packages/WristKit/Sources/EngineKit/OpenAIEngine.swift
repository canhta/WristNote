import Foundation
import NoteKit

/// The Engine that uses OpenAI with the Wearer's own key: `gpt-transcribe` for
/// each Segment, then a text model through the Responses API with
/// JSON-schema structured output for the Note. Request shapes follow
/// docs/research/openai-audio-models.md and the OpenAI API reference.
public struct OpenAIEngine: Engine {
  /// The language hints sent with every transcription (ISO 639-1).
  public static let languages = ["en", "vi"]
  /// The most keywords one transcription request carries.
  static let keywordLimit = 50
  /// The most Segments transcribed at once.
  static let maxConcurrentTranscriptions = 4
  /// The most characters of the previous Segment's transcript in a prompt.
  static let promptTailLimit = 200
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
    let transcripts = try await transcribe(input.segments, vocabulary: input.vocabulary)
    let segments = input.segments.map { segment in
      Segment(
        id: segment.id,
        startMilliseconds: segment.startMilliseconds,
        durationMilliseconds: segment.durationMilliseconds,
        text: transcripts[segment.id]?.text ?? ""
      )
    }
    let extraction = try await extract(from: segments, input: input, model: extractionModel)
    return EngineResult(
      draft: extraction.draft,
      usage: Usage(
        audioSeconds: transcripts.values.map(\.audioSeconds).reduce(0, +),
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

  /// Transcribes every Segment, at most `maxConcurrentTranscriptions` at
  /// once. The Segments are split into that many runs of consecutive
  /// Segments; each run goes in order, so every Segment but the first of its
  /// run is prompted with the tail of the Segment before it.
  private func transcribe(
    _ segments: [SegmentAudio],
    vocabulary: [String]
  ) async throws -> [Int: Transcript] {
    let keywords = Self.keywords(from: vocabulary)
    return try await withThrowingTaskGroup(of: [(Int, Transcript)].self) { group in
      for run in Self.runs(of: segments, count: Self.maxConcurrentTranscriptions) {
        group.addTask {
          var transcripts: [(Int, Transcript)] = []
          var previous: String?
          for segment in run {
            let transcript = try await transcribe(
              segment, prompt: Self.prompt(after: previous), keywords: keywords)
            transcripts.append((segment.id, transcript))
            previous = transcript.text
          }
          return transcripts
        }
      }
      var transcripts: [Int: Transcript] = [:]
      for try await run in group {
        for (id, transcript) in run { transcripts[id] = transcript }
      }
      return transcripts
    }
  }

  private func transcribe(
    _ segment: SegmentAudio,
    prompt: String,
    keywords: [String]
  ) async throws -> Transcript {
    let audio = try Data(contentsOf: segment.audio)
    var form = MultipartForm()
    form.addField("model", configuration.transcription.id)
    for language in Self.languages {
      form.addField("languages[]", language)
    }
    for keyword in keywords {
      form.addField("keywords[]", keyword)
    }
    form.addField("prompt", prompt)
    form.addField("response_format", "json")
    form.addFile(
      "file", fileName: "segment-\(segment.id).m4a", contentType: "audio/mp4", data: audio)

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
      audioSeconds: seconds ?? Double(segment.durationMilliseconds) / 1000
    )
  }

  /// `items` split into at most `count` runs of consecutive items, as even
  /// in length as possible.
  static func runs<Element>(of items: [Element], count: Int) -> [ArraySlice<Element>] {
    let runCount = min(count, items.count)
    guard runCount > 0 else { return [] }
    var runs: [ArraySlice<Element>] = []
    var start = 0
    for index in 0..<runCount {
      let length = items.count / runCount + (index < items.count % runCount ? 1 : 0)
      runs.append(items[start..<(start + length)])
      start += length
    }
    return runs
  }

  /// The transcription prompt for a Segment that follows one transcribed as
  /// `previous`: the context, then the last words of `previous` on one line.
  static func prompt(after previous: String?) -> String {
    var tail: [Substring] = []
    var length = 0
    for word in (previous ?? "").split(whereSeparator: \.isWhitespace).reversed() {
      length += word.count + (tail.isEmpty ? 0 : 1)
      if length > promptTailLimit { break }
      tail.insert(word, at: 0)
    }
    guard !tail.isEmpty else { return transcriptionPrompt }
    return "\(transcriptionPrompt) The speech continues from: \(tail.joined(separator: " "))"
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
    let reply: StructuredReply<NoteSchema.Note> = try await respond(
      model: model,
      instructions: NoteSchema.instructions,
      input: NoteSchema.userMessage(segments: segments, input: input),
      schemaName: "note",
      schema: NoteSchema.jsonSchema
    )
    return Extraction(
      draft: reply.value.draft(segments: segments, timeZone: input.timeZone),
      tokens: reply.tokens
    )
  }

  // MARK: - Answers

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    let model = configuration.answer
    let reply: StructuredReply<AnswerSchema.Answer> = try await respond(
      model: model,
      instructions: AnswerSchema.instructions,
      input: AnswerSchema.userMessage(input),
      schemaName: "answer",
      schema: AnswerSchema.jsonSchema
    )
    return AnswerResult(
      draft: reply.value.draft,
      usage: Usage(audioSeconds: 0, tokensByModel: [model.id: reply.tokens])
    )
  }

  // MARK: - Responses API

  private struct StructuredReply<Value> {
    let value: Value
    let tokens: TokenUsage
  }

  /// One Responses API call under a strict JSON schema, decoded as `Value`.
  private func respond<Value: Decodable>(
    model: ModelConfiguration.TextModel,
    instructions: String,
    input: String,
    schemaName: String,
    schema: [String: Any]
  ) async throws -> StructuredReply<Value> {
    let body: [String: Any] = [
      "model": model.id,
      "instructions": instructions,
      "input": input,
      "store": false,
      "text": [
        "format": [
          "type": "json_schema",
          "name": schemaName,
          "strict": true,
          "schema": schema,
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
      let value = try? JSONDecoder().decode(Value.self, from: Data(text.utf8)),
      let usage = reply.usage
    else {
      throw EngineError.malformedResponse
    }
    return StructuredReply(
      value: value,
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
