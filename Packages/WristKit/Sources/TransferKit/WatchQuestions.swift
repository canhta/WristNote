import Foundation
import NoteKit
import Observation
import os

/// The Wearer's latest question about a Note and where its answer is. The
/// question goes to the iPhone, which asks the Engine; the answer, and an
/// audio clip of each Evidence Segment, come back. Only the latest question
/// is kept: asking again, or cancelling, drops the earlier one and its clips.
@MainActor @Observable
public final class WatchQuestions {
  public enum State: Equatable, Sendable {
    case idle
    case waiting(question: String)
    case answered(question: String, Answer)
    case failed(question: String, QuestionFailure)
  }

  public private(set) var state: State = .idle
  /// The Evidence Segments whose clip has arrived.
  private var arrivedClips: Set<Int> = []

  /// The clips of the current answer's Evidence.
  nonisolated let clips: ClipStore

  @ObservationIgnored private let requests: UserInfoOutbox
  @ObservationIgnored private var current: Question?
  @ObservationIgnored private var askedAt = ContinuousClock.now
  private let logger = Logger(category: "WatchQuestions")

  /// - Parameters:
  ///   - clips: Where the clips of an answer's Evidence are kept; emptied,
  ///     because no question outlives the app.
  ///   - requests: The way to the iPhone.
  public init(clips: ClipStore, requests: UserInfoOutbox) {
    self.clips = clips
    self.requests = requests
    removeClips()
  }

  /// The answer clips in the app's Application Support folder.
  public convenience init(requests: UserInfoOutbox) {
    let clips: ClipStore
    do {
      clips = try ClipStore.applicationSupport("AnswerClips")
    } catch {
      // Without Application Support nothing is kept; clips land nowhere.
      clips = ClipStore(
        directory: FileManager.default.temporaryDirectory.appending(path: "AnswerClips"))
      Logger(category: "WatchQuestions").error("Answer clip store unavailable: \(error)")
    }
    self.init(clips: clips, requests: requests)
  }

  /// Sends a question about a Note to the iPhone and waits for the answer.
  /// It waits in the user-info queue until the iPhone is in range, but fails
  /// at once while the session is not active: an answer much later is worth
  /// nothing.
  public func ask(noteID: UUID, text: String) {
    reset()
    let question = Question(noteID: noteID, text: text)
    current = question
    askedAt = .now
    guard requests.sendIfActivated(question.userInfo) else {
      logger.error("Question \(question.questionID, privacy: .public) not sent: session inactive")
      state = .failed(question: text, .failed)
      return
    }
    state = .waiting(question: text)
  }

  /// Asks the question that got no answer once more.
  public func askAgain() {
    guard let current, case .failed = state else { return }
    ask(noteID: current.noteID, text: current.text)
  }

  /// Drops the question being asked or answered.
  public func cancel() {
    reset()
    current = nil
    state = .idle
  }

  /// The iPhone's reply; one to a question asked before, or cancelled, is
  /// ignored.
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

  /// A clip is in `clips`, before or after the reply that cites it.
  func clipArrived(_ clip: AnswerClipMetadata) {
    guard clip.questionID == current?.questionID else { return }
    arrivedClips.insert(clip.segmentID)
  }

  /// The clip of one Evidence Segment of the current answer, once it has arrived.
  public func clip(segmentID: Int) -> URL? {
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
    removeClips()
  }

  private func removeClips() {
    do {
      try clips.removeAll()
    } catch {
      logger.error("Answer clips not removed: \(error)")
    }
  }
}
