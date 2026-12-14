import Foundation
import NoteKit
import Observation
import TransferKit
import os

/// The Wearer's latest question about a Note and where its answer is. The
/// question goes to the iPhone, which asks the Engine; the answer, and an
/// audio clip of each Evidence Segment, come back. Only the latest question
/// is kept: asking again, or cancelling, drops the earlier one and its clips.
@MainActor @Observable
final class QuestionModel {
  enum State: Equatable {
    case idle
    case waiting(question: String)
    case answered(question: String, Answer)
    case failed(question: String, QuestionFailure)
  }

  private(set) var state: State = .idle
  /// The Evidence Segments whose clip has arrived.
  private(set) var arrivedClips: Set<Int> = []

  /// Sends a question to the iPhone; false when it could not be queued.
  @ObservationIgnored var sendQuestion: (Question) -> Bool = { _ in false }
  @ObservationIgnored let clips: ClipStore

  @ObservationIgnored private var current: Question?
  @ObservationIgnored private var askedAt = ContinuousClock.now
  private let logger = Logger(category: "QuestionModel")

  init() {
    clips =
      (try? ClipStore.applicationSupport("AnswerClips"))
      ?? ClipStore(
        directory: FileManager.default.temporaryDirectory.appending(
          path: "AnswerClips", directoryHint: .isDirectory))
    try? clips.removeAll()
  }

  /// Sends `question` about a Note to the iPhone and waits for the answer.
  func ask(noteID: UUID, text: String) {
    reset()
    let question = Question(noteID: noteID, text: text)
    current = question
    askedAt = .now
    guard sendQuestion(question) else {
      state = .failed(question: text, .failed)
      return
    }
    state = .waiting(question: text)
  }

  /// Drops the question being asked or answered.
  func cancel() {
    reset()
    current = nil
    state = .idle
  }

  func replyArrived(_ reply: QuestionReply) {
    guard let current, reply.questionID == current.questionID, case .waiting = state else {
      return
    }
    logger.info(
      "Question \(reply.questionID, privacy: .public) replied after \(self.askedAt.duration(to: .now), privacy: .public)"
    )
    switch reply.outcome {
    case .answered(let answer):
      state = .answered(question: current.text, answer)
      arrivedClips = Set(answer.evidence.map(\.segmentID).filter(hasClip))
    case .failed(let failure):
      state = .failed(question: current.text, failure)
    }
  }

  func clipArrived(_ clip: AnswerClipMetadata) {
    guard clip.questionID == current?.questionID else { return }
    arrivedClips.insert(clip.segmentID)
  }

  /// The clip of one Evidence Segment of the current answer, once it has arrived.
  func clip(segmentID: Int) -> URL? {
    guard let current, arrivedClips.contains(segmentID) else { return nil }
    return clips.clip(for: AnswerClipMetadata(questionID: current.questionID, segmentID: segmentID))
  }

  private func hasClip(_ segmentID: Int) -> Bool {
    guard let current else { return false }
    return clips.clip(for: AnswerClipMetadata(questionID: current.questionID, segmentID: segmentID))
      != nil
  }

  private func reset() {
    arrivedClips = []
    try? clips.removeAll()
  }
}
