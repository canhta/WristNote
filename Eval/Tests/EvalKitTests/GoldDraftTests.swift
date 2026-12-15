import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// Answers OpenAI requests by endpoint, the way the documented API replies,
/// and remembers every request.
actor EndpointTransport: HTTPTransport {
  private let transcript: String
  /// The drafting model's structured output, as JSON text.
  private let draft: String
  private(set) var requests: [URLRequest] = []

  init(transcript: String, draft: String) {
    self.transcript = transcript
    self.draft = draft
  }

  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    let body: [String: Any]
    switch request.url?.lastPathComponent {
    case "transcriptions":
      body = ["text": transcript, "usage": ["type": "duration", "seconds": 2.0]]
    case "responses":
      body = [
        "status": "completed",
        "output": [["type": "message", "content": [["type": "output_text", "text": draft]]]],
        "usage": [
          "input_tokens": 1_000_000, "input_tokens_details": ["cached_tokens": 0],
          "output_tokens": 0,
        ],
      ]
    default:
      throw URLError(.unsupportedURL)
    }
    guard
      let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw URLError(.badServerResponse) }
    return (try JSONSerialization.data(withJSONObject: body), response)
  }

  /// The `model` field of each request: a JSON body's, or a multipart form's.
  func models() -> [String] {
    requests.compactMap { request in
      guard let body = request.httpBody else { return nil }
      if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
        return json["model"] as? String
      }
      let text = String(decoding: body, as: UTF8.self)
      guard let range = text.range(of: "name=\"model\"\r\n\r\n") else { return nil }
      return String(text[range.upperBound...].prefix { !$0.isNewline })
    }
  }
}

@Suite struct DraftGoldOptionsTests {
  @Test func takesTheAudioAndTheKind() throws {
    let options = try DraftGoldOptions([
      "/tmp/memo-x/audio.m4a", "--kind", "meeting", "--language", "mixed",
    ])
    #expect(options.audio.path() == "/tmp/memo-x/audio.m4a")
    #expect(options.kind == .meeting)
    #expect(options.language == .mixed)
    #expect(options.envFile.path().hasSuffix("privates/.env"))
  }

  @Test func theEnvFileCanBeNamed() throws {
    let options = try DraftGoldOptions([
      "--kind", "lecture", "--language", "accent", "--env", "/tmp/keys.env", "/tmp/a.m4a",
    ])
    #expect(options.kind == .lecture)
    #expect(options.language == .accentedEnglish)
    #expect(options.envFile.path() == "/tmp/keys.env")
    #expect(options.audio.path() == "/tmp/a.m4a")
  }

  @Test func theKindIsRequiredAndIsMemoMeetingOrLecture() {
    #expect(throws: DraftGoldOptions.Usage.self) {
      try DraftGoldOptions(["/tmp/a.m4a", "--language", "en"])
    }
    #expect(throws: DraftGoldOptions.Usage.self) {
      try DraftGoldOptions(["/tmp/a.m4a", "--kind", "auto", "--language", "en"])
    }
    #expect(throws: DraftGoldOptions.Usage.self) {
      try DraftGoldOptions(["--kind", "memo", "--language", "en"])
    }
  }

  @Test func theLanguageMixIsRequiredAndIsEnAccentOrMixed() {
    #expect(throws: DraftGoldOptions.Usage.self) {
      try DraftGoldOptions(["/tmp/a.m4a", "--kind", "memo"])
    }
    #expect(throws: DraftGoldOptions.Usage.self) {
      try DraftGoldOptions(["/tmp/a.m4a", "--kind", "memo", "--language", "vi"])
    }
  }
}

@Suite struct GoldDrafterTests {
  private let draftReply = """
    {"vocabulary": ["Lan"], "items": [
      {"kind": "commitment", "text": "Send Lan the deck on Friday.", "mustMention": ["deck"]},
      {"kind": "followUp", "text": "Hoa books the room.", "mustMention": ["room|phong"]}
    ]}
    """

  private func recording() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "draft-gold-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let audio = folder.appending(path: "audio.m4a")
    try EvalFixture.writeTone(seconds: 2, to: audio)
    return audio
  }

  private func drafter(_ transport: EndpointTransport) -> GoldDrafter {
    GoldDrafter(engine: OpenAIEngine(apiKey: "test-key", transport: transport))
  }

  @Test func theDraftingModelIsNotOneOfTheExtractionCandidates() {
    let candidates = ModelConfiguration.extractionCandidates.map(\.id)
    #expect(!candidates.contains(ModelConfiguration.goldDrafting.id))
    #expect(!ModelConfiguration.current.allModelIDs.contains(ModelConfiguration.goldDrafting.id))
  }

  @Test func writesAnUnreviewedGoldNoteAndTheTranscriptNextToTheAudio() async throws {
    let audio = try recording()
    let transport = EndpointTransport(
      transcript: "I will send Lan the deck on Friday.", draft: draftReply)

    let drafted = try await drafter(transport).draft(audio: audio, kind: .meeting, language: .mixed)

    let folder = audio.deletingLastPathComponent()
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let gold = try decoder.decode(
      GoldNote.self, from: Data(contentsOf: folder.appending(path: "gold.json")))
    #expect(gold.reviewed == false)
    #expect(gold.mode == .meeting)
    #expect(gold.language == .mixed)
    #expect(gold.vocabulary == ["Lan"])
    #expect(
      gold.items == [
        GoldItem(kind: .commitment, text: "Send Lan the deck on Friday.", mustMention: ["deck"]),
        GoldItem(kind: .followUp, text: "Hoa books the room.", mustMention: ["room|phong"]),
      ])
    #expect(gold.timeZone == TimeZone.current.identifier)
    let transcript = try String(
      contentsOf: folder.appending(path: "transcript.txt"), encoding: .utf8)
    #expect(transcript.contains("I will send Lan the deck on Friday."))
    #expect(drafted.items == 2)
    #expect(drafted.gold == folder.appending(path: "gold.json"))
  }

  @Test func transcribesWithTheConfiguredTranscriptionModelAndDraftsWithTheDraftingModel()
    async throws
  {
    let transport = EndpointTransport(transcript: "Hello.", draft: draftReply)

    let drafted = try await drafter(transport).draft(
      audio: try recording(), kind: .memo, language: .english)

    let models = await transport.models()
    #expect(models.first == ModelConfiguration.current.transcription.id)
    #expect(models.last == ModelConfiguration.goldDrafting.id)
    #expect(models.dropLast().allSatisfy { $0 == "gpt-transcribe" })
    // 2 s of audio at the transcription price plus 1M input tokens at the drafting price.
    let expected =
      Decimal(2) / 60 * ModelConfiguration.current.transcription.dollarsPerAudioMinute
      + ModelConfiguration.goldDrafting.dollarsPerMillionInputTokens
    #expect(drafted.cost == expected)
  }

  @Test func neverOverwritesAGoldNote() async throws {
    let audio = try recording()
    let gold = audio.deletingLastPathComponent().appending(path: "gold.json")
    try Data("{\"kept\": true}".utf8).write(to: gold)
    let transport = EndpointTransport(transcript: "Hello.", draft: draftReply)

    await #expect(throws: GoldDrafter.GoldNoteExists.self) {
      try await drafter(transport).draft(audio: audio, kind: .memo, language: .english)
    }

    #expect(try String(contentsOf: gold, encoding: .utf8) == "{\"kept\": true}")
    #expect(await transport.requests.isEmpty)
  }
}
