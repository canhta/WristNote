import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// A transport that remembers its requests and replies from a script.
actor FakeTransport: HTTPTransport {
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

private func request(_ path: String, body: String = "{}") throws -> URLRequest {
  var request = URLRequest(url: try #require(URL(string: "https://api.openai.com/v1/\(path)")))
  request.httpMethod = "POST"
  request.setValue("Bearer go-key", forHTTPHeaderField: "Authorization")
  request.httpBody = Data(body.utf8)
  return request
}

private let goReply = """
  {"status": "completed", "usage": {"input_tokens": 44, "output_tokens": 16,
   "opencode": {"billing_source": "go", "list_cost": 0.0000124, "allowance": 0.0000496,
   "tokens": {"input": 44, "output": 16, "reasoning": 0}}}}
  """

@Suite struct OpenCodeGoTransportTests {
  @Test func aRequestToOpenAIGoesToTheGoEndpointWithTheSessionHeader() async throws {
    let inner = FakeTransport([(200, goReply)])
    let transport = OpenCodeGoTransport(inner: inner, session: "eval-run-1")

    _ = try await transport.send(
      try request("responses", body: #"{"model":"gpt-6-luna"}"#), for: UUID())

    let sent = try #require(await inner.requests.first)
    #expect(sent.url?.absoluteString == "https://opencode.ai/inference/go/openai/v1/responses")
    #expect(sent.value(forHTTPHeaderField: "x-opencode-session") == "eval-run-1")
    #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer go-key")
    #expect(sent.httpBody == Data(#"{"model":"gpt-6-luna"}"#.utf8))
    #expect(sent.httpMethod == "POST")
  }

  @Test func transcriptionIsNotOnGoAndIsRefusedBeforeAnythingIsSent() async throws {
    let inner = FakeTransport([])
    let transport = OpenCodeGoTransport(inner: inner, session: "s")

    await #expect(throws: InferenceError.transcriptionNotOnGo) {
      try await transport.send(try request("audio/transcriptions"), for: UUID())
    }
    #expect(await inner.requests.isEmpty)
  }

  @Test func theAllowanceAndListCostOfEveryReplyAreAddedUp() async throws {
    let transport = OpenCodeGoTransport(
      inner: FakeTransport([(200, goReply), (200, goReply), (429, "{}")]), session: "s")

    for _ in 0..<3 { _ = try await transport.send(try request("responses"), for: UUID()) }

    let usage = await transport.usage()
    #expect(usage.calls == 3)
    #expect(usage.failedCalls == 1)
    #expect(abs(usage.allowance - 0.0000992) < 1e-12)
    #expect(abs(usage.listCost - 0.0000248) < 1e-12)
    #expect(usage.inputTokens == 88)
    #expect(usage.outputTokens == 32)
  }

  /// What Go answers, now and then, to a request it serves on another try.
  private let blocked =
    #"{"model":"gpt-6-luna","error":{"code":"invalid_response","message":"Request blocked.","param":null,"type":"invalid_request_error"}}"#

  @Test func aRequestGoBlocksForAMomentIsSentAgain() async throws {
    let invalidPrompt = #"{"error":{"code":"invalid_prompt","message":"Request blocked."}}"#
    let inner = FakeTransport([(400, blocked), (400, invalidPrompt), (200, goReply)])
    let transport = OpenCodeGoTransport(inner: inner, session: "s", retryDelay: .zero)

    let (_, response) = try await transport.send(try request("responses"), for: UUID())

    #expect(response.statusCode == 200)
    #expect(await inner.requests.count == 3)
    let usage = await transport.usage()
    #expect(usage.calls == 3)
    #expect(usage.failedCalls == 2)
  }

  @Test func aBlockThatOutlastsTheRetriesIsReturnedAndAnyOther400IsNotRetried() async throws {
    let always = FakeTransport(Array(repeating: (400, blocked), count: 10))
    let transport = OpenCodeGoTransport(inner: always, session: "s", retryDelay: .zero)
    let (_, response) = try await transport.send(try request("responses"), for: UUID())
    #expect(response.statusCode == 400)
    #expect(await always.requests.count == OpenCodeGoTransport.attempts)

    let other = FakeTransport([(400, #"{"error":{"code":"invalid_value","param":"text"}}"#)])
    _ = try await OpenCodeGoTransport(inner: other, session: "s", retryDelay: .zero).send(
      try request("responses"), for: UUID())
    #expect(await other.requests.count == 1)
  }

  @Test func aReplyWithoutGoUsageStillPassesThrough() async throws {
    let transport = OpenCodeGoTransport(
      inner: FakeTransport([(200, "not json")]), session: "s")

    let (data, response) = try await transport.send(try request("responses"), for: UUID())

    #expect(response.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self) == "not json")
    #expect(await transport.usage().calls == 1)
  }
}

@Suite struct InferenceOptionsTests {
  @Test func theFlagsChooseTheEndpointAndTheTranscription() throws {
    let options = try EvalOptions(["--inference", "opencode-go", "--transcription", "replay"])
    #expect(options.inference == .opencodeGo)
    #expect(options.transcription == .replay)
    #expect(try EvalOptions([]).inference == nil)
    #expect(try EvalOptions(["--transcription", "live"]).transcription == .live)
    #expect(try EvalOptions([]).transcription == .live)
    #expect(try EvalOptions(["--transcription", "reference"]).transcription == .reference)
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--inference", "azure"]) }
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--transcription", "never"]) }
  }

  @Test func theGoldenSetRefusesReplayedTranscriptionAndGoWithLiveTranscription() throws {
    #expect(throws: EvalOptions.InferenceOnGolden.self) {
      try EvalOptions(["--set", "golden", "--inference", "opencode-go"])
    }
    #expect(throws: EvalOptions.InferenceOnGolden.self) {
      try EvalOptions(["--transcription", "replay", "--set", "golden"])
    }
    #expect(throws: EvalOptions.InferenceOnGolden.self) {
      try EvalOptions([
        "--transcription", "replay", "--set", "golden", "--inference", "opencode-go",
      ])
    }
    #expect(try EvalOptions(["--set", "golden", "--inference", "openai"]).inference == .openai)
  }

  @Test func theGoldenSetExtractsFromItsReferenceTranscriptOnEitherEndpoint() throws {
    let go = try EvalOptions([
      "--set", "golden", "--transcription", "reference", "--inference", "opencode-go",
    ])
    #expect(go.transcription == .reference)
    #expect(go.inference == .opencodeGo)
    let env = FileManager.default.temporaryDirectory.appending(path: "env-\(UUID().uuidString)")
    try "EVAL_INFERENCE=opencode-go\n".write(to: env, atomically: true, encoding: .utf8)
    let fromEnv = try EvalOptions.commandLine([
      "--set", "golden", "--transcription", "reference", "--env", env.path(),
    ])
    #expect(fromEnv.inference == .opencodeGo)
    let live = try EvalOptions.commandLine(["--set", "golden", "--env", env.path()])
    #expect(live.inference == .openai)
  }

  @Test func aJudgeModelIsNamedByID() throws {
    #expect(try EvalOptions(["--judge-model", "gpt-6-luna"]).judgeModel == "gpt-6-luna")
    #expect(try EvalOptions([]).judgeModel == nil)
  }

  @Test func theIndependentJudgeIsAKnownJudgeModelAndNoExtractionCandidate() throws {
    let independent = try ModelConfiguration.judgeModel(id: "claude-haiku-5-5")
    #expect(independent == ModelConfiguration.independentJudge)
    #expect(!ModelConfiguration.extractionCandidates.map(\.id).contains(independent.id))
    #expect(throws: ModelConfiguration.UnknownJudgeModel.self) {
      try ModelConfiguration.judgeModel(id: "gemini-4-argon")
    }
  }

  @Test func theEnvFileCanChooseTheEndpointAndTheFlagWins() throws {
    let env = FileManager.default.temporaryDirectory.appending(path: "env-\(UUID().uuidString)")
    try "OPENCODE_API_KEY=go-secret\nEVAL_INFERENCE=opencode-go\n".write(
      to: env, atomically: true, encoding: .utf8)

    #expect(try Inference.resolve(flag: nil, envFile: env) == .opencodeGo)
    #expect(try Inference.resolve(flag: .openai, envFile: env) == .openai)
    #expect(try Secrets.value(named: "OPENCODE_API_KEY", envFile: env) == "go-secret")
    let empty = FileManager.default.temporaryDirectory.appending(path: "env-\(UUID().uuidString)")
    try "OPENAI_API_KEY=k\n".write(to: empty, atomically: true, encoding: .utf8)
    #expect(try Inference.resolve(flag: nil, envFile: empty) == .openai)
    #expect(throws: Secrets.Missing.self) {
      try Secrets.value(named: "OPENCODE_API_KEY", envFile: empty)
    }
    let wrong = FileManager.default.temporaryDirectory.appending(path: "env-\(UUID().uuidString)")
    try "EVAL_INFERENCE=azure\n".write(to: wrong, atomically: true, encoding: .utf8)
    #expect(throws: Inference.Unknown.self) { try Inference.resolve(flag: nil, envFile: wrong) }
  }
}

/// An Engine that only records the transcripts it is asked to extract from.
actor ExtractionRecorder: Engine {
  nonisolated let takesTemplate = true

  private(set) var transcripts: [[Segment]] = []
  private(set) var madeFromAudio = 0

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    madeFromAudio += 1
    throw EngineError.refused
  }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    transcripts.append(transcript)
    return EngineResult(
      draft: EvalFixture.draft(commitment: "Send the deck.").withSegments(transcript),
      usage: Usage(
        audioSeconds: 0,
        tokensByModel: ["gpt-6-luna": TokenUsage(input: 10, cachedInput: 0, output: 5)]))
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult { throw EngineError.refused }
}

@Suite struct ReplayedTranscriptionTests {
  private func recorded(_ text: String, seconds: Double) -> ReplayedTranscription.Recording {
    ReplayedTranscription.Recording(
      segments: [Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 1000, text: text)],
      audioSeconds: seconds)
  }

  @Test func aReplayedNoteIsExtractedFromTheRecordedTranscriptWithoutTranscribing() async throws {
    let inner = ExtractionRecorder()
    let name = "memo-a"
    let engine = ReplayEngine(
      inner: inner,
      transcripts: [
        Evaluation.noteID(forRecording: name): recorded("I will send the deck.", seconds: 42)
      ])
    let input = EngineInput(
      noteID: Evaluation.noteID(forRecording: name), segments: [], durationMilliseconds: 1000,
      mode: .memo, recordedAt: Date(), timeZone: .gmt, vocabulary: [])

    let result = try await engine.makeNote(from: input)

    let given = try #require(await inner.transcripts.first)
    #expect(given.map(\.text) == ["I will send the deck."])
    #expect(result.usage.audioSeconds == 42)
    #expect(result.usage.tokensByModel["gpt-6-luna"]?.input == 10)
    #expect(await inner.madeFromAudio == 0)
  }

  @Test func aRecordingWithNoRecordedTranscriptionIsAnErrorThatNamesNothingElse() async throws {
    let engine = ReplayEngine(inner: ExtractionRecorder(), transcripts: [:])
    let input = EngineInput(
      noteID: UUID(), segments: [], durationMilliseconds: 1000, mode: .memo, recordedAt: Date(),
      timeZone: .gmt, vocabulary: [])

    await #expect(throws: InferenceError.noRecordedTranscription) {
      try await engine.makeNote(from: input)
    }
  }

  @Test func theTranscriptionsAreReadFromTheCassettesByFixture() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "cass-\(UUID().uuidString)")
    let draft = EvalFixture.draft(commitment: "Send the deck.", transcript: "I will send the deck.")
    let usage = Usage(audioSeconds: 12.5, tokensByModel: [:])
    let result = StatFixture.result("memo-a", right: true)
    let scored = try #require(result.scored)
    let made = FixtureResult(
      name: "memo-a", mode: .memo, language: .english, condition: .clean,
      outcome: .scored(
        FixtureResult.Scored(
          score: scored.score, gold: scored.gold, draft: draft, referenceDraft: draft,
          markContexts: [],
          usage: usage, cost: 0, referenceCost: 0, referenceUsage: usage)),
      elapsed: .seconds(1))
    _ = try Cassette(
      fixture: "memo-a", gold: scored.gold, durationMilliseconds: 1000, results: [made]
    )
    .write(into: folder)

    let loaded = try ReplayedTranscription.load(from: folder)

    let recording = try #require(loaded[Evaluation.noteID(forRecording: "memo-a")])
    #expect(recording.segments.map(\.text) == ["I will send the deck."])
    #expect(recording.audioSeconds == 12.5)
    #expect(loaded.count == 1)
  }

  @Test func aRecordingGetsTheSameNoteIDEveryTimeAndAnotherRecordingAnother() {
    #expect(Evaluation.noteID(forRecording: "memo-a") == Evaluation.noteID(forRecording: "memo-a"))
    #expect(Evaluation.noteID(forRecording: "memo-a") != Evaluation.noteID(forRecording: "memo-b"))
  }
}

@Suite struct InferenceReportTests {
  private func record(inference: String, transcription: TranscriptionSource) -> RunRecord {
    RunRecord(
      date: Date(timeIntervalSince1970: 0), set: .dev,
      description: RunDescription(
        engine: "OpenAI", configuration: .current, keywords: true, runs: 1, inference: inference,
        transcription: transcription),
      report: StatFixture.report([[true, false]]), judge: nil)
  }

  @Test func aGoRunWithReplayedTranscriptionSaysSoInItsReport() {
    let text = record(inference: "opencode-go", transcription: .replay).markdown

    #expect(text.contains("Inference: opencode-go"))
    #expect(text.contains("transcription replayed from the cassettes, not re-measured"))
    #expect(text.contains("list-price estimate"))
  }

  @Test func anOrdinaryRunSaysNothingOfTheKind() {
    let text = record(inference: "openai", transcription: .live).markdown

    #expect(!text.contains("replayed"))
    #expect(!text.contains("not measured"))
    #expect(!text.contains("list-price estimate"))
  }

  @Test func aRunOnTheReferenceTranscriptSaysTranscriptionWasNotMeasured() {
    let text = record(inference: "opencode-go", transcription: .reference).markdown

    #expect(
      text.contains(
        "transcription not measured: the Engine extracted from each fixture's reference transcript")
    )
    #expect(text.contains("| Transcription (not measured) |"))
    #expect(!text.contains("replayed"))
  }
}

@Suite struct JudgeIsExtractionModelReportTests {
  private func markdown(judge model: String) async throws -> String {
    let calibration = try await CalibrationSplit.heldOut.calibrate(KnownJudge(model: model))
    return RunRecord(
      date: Date(timeIntervalSince1970: 0), set: .dev,
      description: RunDescription(
        engine: "OpenAI", configuration: .current, keywords: true, runs: 1),
      report: StatFixture.report([[true, false]]),
      judge: JudgeRecord(model: model, calibration: calibration, cost: 0)
    ).markdown
  }

  @Test func aJudgeThatIsTheExtractionModelLabelsTheAbsoluteScores() async throws {
    let text = try await markdown(judge: "gpt-6-luna")

    #expect(text.contains("judge = extraction model; absolute values may be optimistic"))
    #expect(text.contains("Compare only systems on the same extraction model"))
  }

  @Test func anotherJudgeNeedsNoSuchLabel() async throws {
    #expect(try await !markdown(judge: "gpt-6.2-sol").contains("absolute values may be optimistic"))
  }
}
