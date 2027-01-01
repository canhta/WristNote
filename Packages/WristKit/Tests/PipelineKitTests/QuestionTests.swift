import AVFoundation
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing

@testable import PipelineKit

/// A question about a stored Note goes through the Engine's answer
/// capability, and what comes back is validated before the Watch sees it.
@Suite struct QuestionTests {
  struct Setup {
    let answerer: QuestionAnswerer
    let container: ModelContainer
    let noteID: UUID
    let audioDirectory: URL
  }

  static let transcript = [
    Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 4_000, text: "Minh wants numbers."),
    Segment(id: 1, startMilliseconds: 6_000, durationMilliseconds: 3_000, text: "I send the deck."),
    Segment(
      id: 2, startMilliseconds: 9_000, durationMilliseconds: 3_000, text: "Hoa books a room."),
    Segment(id: 3, startMilliseconds: 12_000, durationMilliseconds: 2_000, text: "Launch is May."),
  ]

  /// A ready Note with `transcript` and 15 s of audio.
  func setup(
    engine: (any Engine)?,
    status: NoteStatus = .ready,
    segments: [Segment] = QuestionTests.transcript,
    withAudio: Bool = true,
    block: EngineSelection.Block = .openAIKeyNeeded,
    now: @escaping @Sendable () -> Date = { .now }
  ) throws -> Setup {
    let container = try Fixture.container()
    let audioDirectory = try Fixture.directory()
    let noteID = UUID()
    let context = ModelContext(container)
    let note = Note(id: noteID, recordedAt: Date(timeIntervalSince1970: 1_797_213_600))
    note.status = status
    note.segments = segments
    if withAudio {
      let file = "\(noteID.uuidString).m4a"
      try Fixture.writeTone(to: audioDirectory.appending(path: file), milliseconds: 15_000)
      note.recording = Recording(mode: .memo, durationMilliseconds: 15_000, audioFileName: file)
    } else {
      note.recording = Recording(mode: .memo, durationMilliseconds: 15_000, audioFileName: "")
    }
    context.insert(note)
    try context.save()
    let answerer = QuestionAnswerer(
      modelContainer: container, audioDirectory: audioDirectory,
      engine: { () throws(EngineSelection.Block) in
        guard let engine else { throw block }
        return engine
      },
      now: now)
    return Setup(
      answerer: answerer, container: container, noteID: noteID, audioDirectory: audioDirectory)
  }

  func engine(_ draft: AnswerDraft) -> ScriptedEngine {
    ScriptedEngine(.failure, answers: .draft(draft))
  }

  func answer(_ result: QuestionResult) throws -> Answer {
    guard case .answered(let answer) = result.reply.outcome else {
      Issue.record("expected an answer, got \(result.reply.outcome)")
      throw CancellationError()
    }
    return answer
  }

  // MARK: - Answers

  @Test func anAnswerFromTheTranscriptCarriesItsEvidenceSegmentsWithTheirPlaceInTheRecording()
    async throws
  {
    let engine = engine(
      AnswerDraft(text: "Minh wants the numbers.", isInTranscript: true, segmentIDs: [0, 1]))
    let setup = try setup(engine: engine)
    let request = Question(noteID: setup.noteID, text: "What does Minh want?")

    let result = await setup.answerer.answer(request)

    #expect(result.reply.questionID == request.questionID)
    #expect(result.reply.noteID == setup.noteID)
    #expect(
      try answer(result)
        == Answer(
          text: "Minh wants the numbers.",
          isFromTranscript: true,
          evidence: [
            EvidenceSegment(segmentID: 0, startMilliseconds: 0, durationMilliseconds: 4_000),
            EvidenceSegment(segmentID: 1, startMilliseconds: 6_000, durationMilliseconds: 3_000),
          ]))
  }

  @Test func theEngineGetsTheQuestionAndOnlyThisNotesTranscript() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine)

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "  What now?  "))

    let input = try #require(await engine.questions.first)
    #expect(input.question == "What now?")
    #expect(input.segments == Self.transcript)
    #expect(input.noteID == setup.noteID)
    #expect(input.recordedAt == Date(timeIntervalSince1970: 1_797_213_600))
  }

  @Test func aQuestionLongerThanTheLimitIsCutBeforeTheEngineSeesIt() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine)

    _ = await setup.answerer.answer(
      Question(
        noteID: setup.noteID, text: String(repeating: "a", count: Question.characterLimit * 2)
      ))

    let input = try #require(await engine.questions.first)
    #expect(input.question.count == Question.characterLimit)
  }

  @Test func anAnswerLongerThanSixtyWordsIsCutToSixty() async throws {
    let long = (1...90).map { "word\($0)" }.joined(separator: " ")
    let setup = try setup(
      engine: engine(AnswerDraft(text: long, isInTranscript: true, segmentIDs: [0])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Tell me all"))

    let words = try answer(result).text.split(whereSeparator: \.isWhitespace)
    #expect(words.count == Answer.wordLimit)
    #expect(words.first == "word1")
    #expect(words.last == "word60")
  }

  @Test func anAnswerOfExactlySixtyWordsIsKeptAsWritten() async throws {
    let exact = (1...60).map { "word\($0)" }.joined(separator: " ")
    let setup = try setup(
      engine: engine(AnswerDraft(text: exact, isInTranscript: true, segmentIDs: [0])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Tell me"))

    #expect(try answer(result).text == exact)
  }

  // MARK: - Not in the transcript

  @Test func whenTheTranscriptDoesNotHoldTheAnswerTheWearerIsToldSoWithNoEvidence() async throws {
    let setup = try setup(
      engine: engine(
        AnswerDraft(
          text: "Không có trong ghi chú này.", isInTranscript: false, segmentIDs: [0])))

    let result = await setup.answerer.answer(
      Question(noteID: setup.noteID, text: "Ai thắng trận đấu?"))

    #expect(
      try answer(result)
        == Answer(text: "Không có trong ghi chú này.", isFromTranscript: false, evidence: []))
    #expect(result.clips.isEmpty)
  }

  @Test func aMissingAnswerTextFallsBackToTheStandardSentence() async throws {
    let setup = try setup(
      engine: engine(AnswerDraft(text: "  ", isInTranscript: false, segmentIDs: [])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Who won?"))

    #expect(
      try answer(result)
        == Answer(text: Answer.notInTranscriptText(), isFromTranscript: false, evidence: []))
  }

  @Test func anAnswerThatCitesNoKnownSegmentIsNotTrustedAndCountsAsNotInTheTranscript()
    async throws
  {
    let setup = try setup(
      engine: engine(
        AnswerDraft(text: "It was Tuesday.", isInTranscript: true, segmentIDs: [42, 99])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "When?"))

    #expect(
      try answer(result)
        == Answer(text: Answer.notInTranscriptText(), isFromTranscript: false, evidence: []))
    #expect(result.clips.isEmpty)
  }

  @Test func anAnswerThatCitesNothingIsNotTrusted() async throws {
    let setup = try setup(
      engine: engine(AnswerDraft(text: "It was Tuesday.", isInTranscript: true, segmentIDs: [])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "When?"))

    #expect(try answer(result).isFromTranscript == false)
  }

  // MARK: - Evidence

  @Test func unknownSegmentsAreDroppedAndTheRestAreKeptOnceInRecordingOrder() async throws {
    let setup = try setup(
      engine: engine(
        AnswerDraft(text: "Several things.", isInTranscript: true, segmentIDs: [2, 99, 0, 2]))
    )

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Things?"))

    #expect(try answer(result).evidence.map(\.segmentID) == [0, 2])
  }

  @Test func evidenceIsLimitedToThreeSegments() async throws {
    let setup = try setup(
      engine: engine(
        AnswerDraft(text: "Everything.", isInTranscript: true, segmentIDs: [3, 2, 1, 0])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "All?"))

    #expect(try answer(result).evidence.map(\.segmentID) == [0, 1, 2])
    #expect(result.clips.count == Answer.evidenceLimit)
  }

  @Test func eachEvidenceSegmentComesWithAPlayableClipOfTheSameStretchAnItemsEvidenceReplays()
    async throws
  {
    let setup = try setup(
      engine: engine(AnswerDraft(text: "Two things.", isInTranscript: true, segmentIDs: [0, 1])))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Two?"))

    #expect(result.clips.map(\.segmentID) == [0, 1])
    let durations = try result.clips.map { clip -> Double in
      let file = try AVAudioFile(forReading: clip.file)
      return Double(file.length) / file.processingFormat.sampleRate
    }
    // One second of lead-in, then at least five seconds past the Segment's start.
    #expect(abs(durations[0] - 5.0) < 0.2)
    #expect(abs(durations[1] - 6.0) < 0.2)
  }

  @Test func aNoteWhoseAudioWasDeletedStillAnswersButOffersNoReplay() async throws {
    let setup = try setup(
      engine: engine(
        AnswerDraft(text: "Minh wants numbers.", isInTranscript: true, segmentIDs: [0])),
      withAudio: false)

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Minh?"))

    let answer = try answer(result)
    #expect(answer.isFromTranscript)
    #expect(answer.evidence.map(\.segmentID) == [0])
    #expect(result.clips.isEmpty)
  }

  // MARK: - Failures

  func failure(_ result: QuestionResult) -> QuestionFailure? {
    if case .failed(let failure) = result.reply.outcome { return failure }
    return nil
  }

  @Test func aNoteThePhoneDoesNotKnowCannotBeAsked() async throws {
    let setup = try setup(
      engine: engine(AnswerDraft(text: "x", isInTranscript: true, segmentIDs: [0])))

    let result = await setup.answerer.answer(Question(noteID: UUID(), text: "Anything?"))

    #expect(failure(result) == .noteNotReady)
  }

  @Test func aNoteThatIsNotReadyCannotBeAsked() async throws {
    let engine = engine(AnswerDraft(text: "x", isInTranscript: true, segmentIDs: [0]))
    for status in [NoteStatus.syncing, .queued, .processing, .failed] {
      let setup = try setup(engine: engine, status: status)
      let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))
      #expect(failure(result) == .noteNotReady, "status \(status)")
    }
    #expect(await engine.questions.isEmpty)
  }

  /// The Watch says what to do on the iPhone, so it is told which it is: a
  /// key waiting for agreement asked the Wearer to add a key.
  @Test(arguments: [
    (EngineSelection.Block.openAIKeyNeeded, QuestionFailure.keyNeeded),
    (.openAIAgreementNeeded, .agreementNeeded),
    (.openAIKeyUnreadable, .keyUnreadable),
    (.appleIntelligenceUnavailable(.modelNotReady), .appleIntelligenceUnavailable),
    (.onDeviceTranscriptionUnavailable, .transcriptionUnavailable),
  ])
  func aBlockedEngineSaysWhichBlock(
    _ block: EngineSelection.Block, _ expected: QuestionFailure
  ) async throws {
    let setup = try setup(engine: nil, block: block)

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    #expect(failure(result) == expected)
  }

  @Test func aQuestionWithWritingOffSaysSo() async throws {
    let engine = StagedEngine(
      transcription: [FakeStage(.apple)], writing: [], sections: .failure(.writingIsOff))
    let setup = try setup(engine: engine)

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    #expect(failure(result) == .writingIsOff)
  }

  @Test func aNetworkFailureIsReportedAsOffline() async throws {
    let setup = try setup(engine: ScriptedEngine(.failure, answers: .failure(EngineError.network)))

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    #expect(failure(result) == .offline)
  }

  @Test func anyOtherEngineErrorIsReportedAsFailed() async throws {
    for error in [EngineError.invalidKey, .refused, .malformedResponse] {
      let setup = try setup(engine: ScriptedEngine(.failure, answers: .failure(error)))
      let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))
      #expect(failure(result) == .failed, "\(error)")
    }
  }

  @Test func aNoteInWhichNothingWasHeardAnswersWithoutTheEngine() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let silence = [Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 4_000, text: "…")]
    let setup = try setup(engine: engine, segments: silence)

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    #expect(try !answer(result).isFromTranscript)
    #expect(await engine.questions.isEmpty)
  }

  @Test func aBlankQuestionIsNotSentToTheEngine() async throws {
    let engine = engine(AnswerDraft(text: "x", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine)

    let result = await setup.answerer.answer(Question(noteID: setup.noteID, text: " \n "))

    #expect(failure(result) == .failed)
    #expect(await engine.questions.isEmpty)
  }

  @Test func askingDoesNotChangeTheNote() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine)

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    let context = ModelContext(setup.container)
    let note = try #require(try context.fetch(FetchDescriptor<Note>()).first)
    #expect(note.status == .ready)
    #expect(note.segments == Self.transcript)
    #expect(note.usage == .none)
  }

  // MARK: - Usage

  static let model = "gpt-5.4-mini"
  static let questionTokens = TokenUsage(input: 100, cachedInput: 0, output: 20)

  func records(_ setup: Setup) throws -> [QuestionUsage] {
    try ModelContext(setup.container).fetch(FetchDescriptor<QuestionUsage>())
  }

  @Test func whatAQuestionCostsIsKeptWithTheTimeItWasAskedNotOnTheNote() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let asked = Date(timeIntervalSince1970: 1_800_000_000)
    let setup = try setup(engine: engine, now: { asked })

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    let record = try #require(try records(setup).first)
    #expect(try records(setup).count == 1)
    #expect(record.askedAt == asked)
    #expect(record.noteID == setup.noteID)
    #expect(
      record.usage == Usage(audioSeconds: 0, tokensByModel: [Self.model: Self.questionTokens]))
  }

  @Test func aQuestionThatIsNotInTheTranscriptStillCostWhatItCost() async throws {
    let engine = engine(AnswerDraft(text: "", isInTranscript: false, segmentIDs: []))
    let setup = try setup(engine: engine)

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    #expect(try records(setup).map(\.usage.tokensByModel) == [[Self.model: Self.questionTokens]])
  }

  @Test func everyQuestionIsItsOwnRecord() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine)

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "One?"))
    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Two?"))

    #expect(try records(setup).count == 2)
  }

  @Test func aQuestionTheEngineFailedOnCostsNothing() async throws {
    let setup = try setup(
      engine: ScriptedEngine(.failure, answers: .failure(EngineError.rateLimited)))

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))

    #expect(try records(setup).isEmpty)
  }

  @Test func aQuestionThatNeverReachedTheEngineCostsNothing() async throws {
    let engine = engine(AnswerDraft(text: "Yes.", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine, status: .processing)

    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: "Anything?"))
    _ = await setup.answerer.answer(Question(noteID: UUID(), text: "Anything?"))
    _ = await setup.answerer.answer(Question(noteID: setup.noteID, text: " "))

    #expect(try records(setup).isEmpty)
  }

  @Test func theLogsNeverHoldTheQuestionOrTheAnswer() async throws {
    let start = Date.now.addingTimeInterval(-1)
    let engine = engine(
      AnswerDraft(
        text: "WOMBATSPARROW answer sentence", isInTranscript: true, segmentIDs: [0]))
    let setup = try setup(engine: engine)
    let request = Question(
      noteID: setup.noteID, text: "PLATYPUSMARBLE question sentence")

    _ = await setup.answerer.answer(request)

    let messages = try LogPrivacyTests.messages(since: start)
    #expect(messages.contains { $0.contains(request.questionID.uuidString) })
    for message in messages {
      #expect(!message.contains("PLATYPUSMARBLE"))
      #expect(!message.contains("WOMBATSPARROW"))
    }
  }
}
