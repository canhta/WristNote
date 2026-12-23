import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit

/// The Wearer's question and the sync line on the Watch, driven as WCSession
/// drives them: what the iPhone sends comes in through the link, what the
/// Watch asks goes out through its user-info queue.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct WatchLinkTests {
  let userInfo = InMemoryUserInfoSession()
  let questions: WatchQuestions
  let link: WatchChunkLink
  let noteID = UUID()

  init() throws {
    userInfo.isActivated = true
    let requests = UserInfoOutbox(
      session: userInfo, suiteName: "WatchLinkTests-\(UUID())", key: "pending")
    questions = WatchQuestions(
      clips: ClipStore(directory: TestScratch.path("AnswerClips")), requests: requests)
    link = WatchChunkLink(
      files: InMemorySession(), chunks: nil, requests: requests,
      notes: WatchNotes(
        store: nil, evidence: ClipStore(directory: TestScratch.path("Evidence")),
        requests: requests),
      questions: questions, settingsArrived: { _ in }, promptArrived: { _ in },
      templateNamesArrived: { _ in }, etiquetteAcknowledged: {})
  }

  static let answer = Answer(
    text: "By Thursday.", isFromTranscript: true,
    evidence: [
      EvidenceSegment(segmentID: 2, startMilliseconds: 12_000, durationMilliseconds: 6_000)
    ])

  func eventually(_ condition: () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
      try? await Task.sleep(for: .milliseconds(1))
    }
  }

  /// Lets everything the link handed to the main actor run.
  func settle() async {
    for _ in 0..<20 { await Task.yield() }
    try? await Task.sleep(for: .milliseconds(20))
  }

  /// The question the iPhone was sent last.
  func asked() throws -> Question {
    try #require(userInfo.sent.last.flatMap(Question.init(userInfo:)))
  }

  func reply(to question: Question, _ outcome: QuestionOutcome = .answered(answer)) {
    link.receive(
      userInfo: QuestionReply(
        questionID: question.questionID, noteID: question.noteID, outcome: outcome
      ).userInfo)
  }

  func sendClip(of question: Question) throws {
    let file = TestScratch.path("clip.m4a")
    try Data("audio".utf8).write(to: file)
    link.receive(
      file: file,
      metadata: AnswerClipMetadata(questionID: question.questionID, segmentID: 2).transferMetadata)
  }

  @Test func theAnswerToTheQuestionShowsAndItsClipPlaysOnceItArrives() async throws {
    questions.ask(noteID: noteID, text: "When?")
    #expect(questions.state == .waiting(question: "When?"))
    let question = try asked()
    #expect(question.noteID == noteID)

    reply(to: question)
    await eventually { questions.state == .answered(question: "When?", Self.answer) }
    #expect(questions.state == .answered(question: "When?", Self.answer))
    #expect(questions.clip(segmentID: 2) == nil)

    try sendClip(of: question)
    await eventually { questions.clip(segmentID: 2) != nil }
    #expect(questions.clip(segmentID: 2) != nil)
  }

  @Test func aClipThatOvertakesItsReplyPlaysOnceTheReplyIsHere() async throws {
    questions.ask(noteID: noteID, text: "When?")
    let question = try asked()

    try sendClip(of: question)
    await settle()
    #expect(questions.state == .waiting(question: "When?"))
    reply(to: question)
    await eventually { questions.state != .waiting(question: "When?") }

    #expect(questions.state == .answered(question: "When?", Self.answer))
    #expect(questions.clip(segmentID: 2) != nil)
  }

  @Test func aLateReplyToACancelledQuestionChangesNothing() async throws {
    questions.ask(noteID: noteID, text: "When?")
    let cancelled = try asked()
    questions.cancel()

    try sendClip(of: cancelled)
    reply(to: cancelled)
    await settle()
    #expect(questions.state == .idle)

    questions.ask(noteID: noteID, text: "Who?")
    reply(to: cancelled, .failed(.offline))
    await settle()
    #expect(questions.state == .waiting(question: "Who?"))
    #expect(questions.clip(segmentID: 2) == nil)
  }

  @Test func aQuestionThatFailedIsAskedAgainInTheSameWords() async throws {
    questions.ask(noteID: noteID, text: "When?")
    let first = try asked()
    reply(to: first, .failed(.offline))
    await eventually { questions.state == .failed(question: "When?", .offline) }

    questions.askAgain()

    #expect(questions.state == .waiting(question: "When?"))
    let second = try asked()
    #expect(second.noteID == noteID && second.text == "When?")
    #expect(second.questionID != first.questionID, "a late reply to the first is ignored")
    reply(to: second)
    await eventually { questions.state == .answered(question: "When?", Self.answer) }
    questions.askAgain()
    #expect(questions.state == .answered(question: "When?", Self.answer))
  }

  /// A question is worth nothing later, so it is not kept for the session.
  @Test func aQuestionAskedWhileTheSessionIsInactiveFailsAtOnceAndIsNeverSent() {
    userInfo.isActivated = false

    questions.ask(noteID: noteID, text: "When?")

    #expect(questions.state == .failed(question: "When?", .failed))
    userInfo.isActivated = true
    link.sessionActivated(applicationContext: [:], outstanding: [])
    #expect(userInfo.sent.isEmpty)
  }

  func chunk(of recording: UUID, _ sequence: Int, isFinal: Bool = false) -> Chunk {
    Chunk(
      metadata: ChunkMetadata(
        recording: RecordingStart(noteID: recording, mode: .memo), sequence: sequence,
        startMilliseconds: 0, durationMilliseconds: 1_000, isFinal: isFinal),
      file: TestScratch.path("\(sequence).m4a"))
  }

  @Test func atLaunchTheSyncLineFollowsTheFirstRecordingStillOnItsWay() async {
    let first = UUID()

    link.sender.send(chunk(of: first, 0))
    link.sender.send(chunk(of: UUID(), 0))
    link.sender.send(chunk(of: first, 1, isFinal: true))
    await eventually { link.sync.latest?.sentChunks == 2 }

    #expect(
      link.sync.latest
        == SyncProgress(noteID: first, deliveredChunks: 0, sentChunks: 2, isFinalSent: true))
  }

  @Test func theSyncLineFollowsTheRecordingStartedLastNotAnOlderOneStillArriving() async {
    let old = UUID()
    let new = UUID()
    link.sender.send(chunk(of: old, 0, isFinal: true))
    await eventually { link.sync.latest?.noteID == old }

    link.sync.follow(noteID: new)
    #expect(link.sync.latest == nil)
    link.sender.receiptsArrived([ChunkKey(noteID: old, sequence: 0)])
    await settle()
    #expect(link.sync.latest == nil)

    link.sender.send(chunk(of: new, 0))
    await eventually { link.sync.latest != nil }
    #expect(link.sync.latest?.noteID == new)
  }
}
