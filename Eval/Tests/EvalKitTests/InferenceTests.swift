import EngineKit
import Foundation
import NoteKit
import TestScratch
import Testing

@testable import EvalKit

@Suite struct InferenceOptionsTests {
  @Test func theFlagChoosesTheTranscription() throws {
    #expect(try EvalOptions(["--transcription", "replay"]).transcription == .replay)
    #expect(try EvalOptions(["--transcription", "live"]).transcription == .live)
    #expect(try EvalOptions([]).transcription == .live)
    #expect(try EvalOptions(["--transcription", "reference"]).transcription == .reference)
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--inference", "openai"]) }
    #expect(throws: EvalOptions.Usage.self) { try EvalOptions(["--transcription", "never"]) }
  }

  @Test func theGoldenSetRefusesReplayedTranscriptionAndAcceptsTheReferenceTranscript() throws {
    #expect(throws: EvalOptions.ReplayOnGolden.self) {
      try EvalOptions(["--transcription", "replay", "--set", "golden"])
    }
    #expect(try EvalOptions(["--set", "golden"]).transcription == .live)
    #expect(
      try EvalOptions(["--set", "golden", "--transcription", "reference"]).transcription
        == .reference)
  }

  @Test func aJudgeModelIsNamedByID() throws {
    #expect(try EvalOptions(["--judge-model", "gpt-6-luna"]).judgeModel == "gpt-6-luna")
    #expect(try EvalOptions([]).judgeModel == nil)
  }

  @Test func aJudgeModelIsOneOfTheConfiguredModels() throws {
    #expect(try ModelConfiguration.judgeModel(id: nil) == ModelConfiguration.judge)
    #expect(try ModelConfiguration.judgeModel(id: "gpt-5.6-luna").id == "gpt-5.6-luna")
    #expect(throws: ModelConfiguration.UnknownJudgeModel.self) {
      try ModelConfiguration.judgeModel(id: "gemini-4-argon")
    }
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
    let folder = TestScratch.path("cass")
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
  private func record(transcription: TranscriptionSource) -> RunRecord {
    RunRecord(
      date: Date(timeIntervalSince1970: 0), set: .dev,
      description: RunDescription(
        engine: "OpenAI", configuration: .current, keywords: true, runs: 1,
        transcription: transcription),
      report: StatFixture.report([[true, false]]), judge: nil)
  }

  @Test func aRunWithReplayedTranscriptionSaysSoInItsReport() {
    let text = record(transcription: .replay).markdown

    #expect(text.contains("transcription replayed from the cassettes, not re-measured"))
  }

  @Test func anOrdinaryRunSaysNothingOfTheKind() {
    let text = record(transcription: .live).markdown

    #expect(!text.contains("replayed"))
    #expect(!text.contains("not measured"))
  }

  @Test func aRunOnTheReferenceTranscriptSaysTranscriptionWasNotMeasured() {
    let text = record(transcription: .reference).markdown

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
