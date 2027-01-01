import EngineKit
import Foundation
import NoteKit
import SwiftData
import os

/// Answers the Wearer's questions about stored Notes.
///
/// A question goes to the Engine with the Note's transcript and nothing else.
/// What comes back is validated before the Wearer sees it: at most
/// `Answer.wordLimit` words, and an answer is trusted only when it cites
/// Segments the Note has. One that cites none counts as "not in the
/// transcript". The Segments it cites come with short audio clips so the
/// Wearer can replay them. Asking changes nothing in the Note; what it cost
/// is kept as a `QuestionUsage`.
public actor QuestionAnswerer: ModelActor {
  public nonisolated let modelContainer: ModelContainer
  public nonisolated let modelExecutor: any ModelExecutor

  private let audioDirectory: URL
  private let engine: @Sendable () throws(EngineSelection.Block) -> any Engine
  private let now: @Sendable () -> Date
  private let log = Logger(category: "questions")

  public init(
    modelContainer: ModelContainer,
    audioDirectory: URL,
    engine: @escaping @Sendable () throws(EngineSelection.Block) -> any Engine,
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.modelContainer = modelContainer
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    self.audioDirectory = audioDirectory
    self.engine = engine
    self.now = now
  }

  /// Answers `question`; never throws, so the Watch always gets a reply.
  public func answer(_ question: Question) async -> QuestionResult {
    func reply(_ outcome: QuestionOutcome, clips: [AnswerClip] = []) -> QuestionResult {
      QuestionResult(
        reply: QuestionReply(
          questionID: question.questionID, noteID: question.noteID, outcome: outcome),
        clips: clips)
    }

    let text = String(
      question.text.trimmingCharacters(in: .whitespacesAndNewlines)
        .prefix(Question.characterLimit))
    guard !text.isEmpty else { return reply(.failed(.failed)) }
    let stored: Note?
    do {
      stored = try note(question.noteID)
    } catch {
      log.error(
        "Question \(question.questionID, privacy: .public): note \(question.noteID, privacy: .public) unreadable: \(error)"
      )
      return reply(.failed(.failed))
    }
    guard let note = stored, note.status == .ready
    else { return reply(.failed(.noteNotReady)) }
    let transcript = note.segments
    // No Engine is asked to answer from nothing (#123).
    guard transcript.hasWords else {
      return reply(
        .answered(Answer(text: Answer.notInTranscriptText(), isFromTranscript: false, evidence: []))
      )
    }
    let recordedAt = note.recordedAt
    let recordingMilliseconds = note.recording?.durationMilliseconds ?? 0
    let audio = note.recording.flatMap { $0.hasAudio ? $0.audioFileName : nil }
      .map { audioDirectory.appending(path: $0) }

    let engine: any Engine
    do {
      engine = try self.engine()
    } catch {
      log.info(
        "Question \(question.questionID, privacy: .public): the Engine can't run: \(String(describing: error), privacy: .public)"
      )
      return reply(.failed(error.questionFailure))
    }

    let result: AnswerResult
    let started = ContinuousClock.now
    do {
      result = try await engine.answer(
        QuestionInput(
          noteID: question.noteID,
          question: text,
          segments: transcript,
          recordedAt: recordedAt,
          timeZone: .current
        ))
    } catch is WritingIsOff {
      return reply(.failed(.writingIsOff))
    } catch {
      log.error("Question \(question.questionID, privacy: .public): the Engine failed")
      let retryable = (error as? EngineError)?.isRetryable == true
      return reply(.failed(retryable ? .offline : .failed))
    }

    keep(result.usage, of: question)
    let answer = Self.validated(result.draft, against: transcript)
    let clips = answer.evidence.compactMap {
      clip(
        for: $0, of: audio, transcript: transcript, recordingMilliseconds: recordingMilliseconds,
        questionID: question.questionID)
    }
    log.info(
      "Question \(question.questionID, privacy: .public) on note \(question.noteID, privacy: .public): Engine took \(started.duration(to: .now), privacy: .public), grounded \(answer.isFromTranscript), \(answer.evidence.count) evidence, \(clips.count) clips, tokens \(result.usage.tokensByModel.values.map(\.input).reduce(0, +)) in"
    )
    return reply(.answered(answer), clips: clips)
  }

  /// Records what the Engine charged for `question`, whatever its answer was
  /// worth. A failure to save is logged and never costs the Wearer the reply.
  private func keep(_ usage: Usage, of question: Question) {
    modelContext.insert(QuestionUsage(noteID: question.noteID, askedAt: now(), usage: usage))
    do {
      try modelContext.save()
    } catch {
      log.error("Question \(question.questionID, privacy: .public): usage not saved: \(error)")
    }
  }

  // MARK: - Validation

  static func validated(_ draft: AnswerDraft, against transcript: [Segment]) -> Answer {
    let cited = Set(draft.segmentIDs)
    let evidence =
      transcript
      .filter { cited.contains($0.id) }
      .sorted { $0.startMilliseconds < $1.startMilliseconds }
      .prefix(Answer.evidenceLimit)
      .map {
        EvidenceSegment(
          segmentID: $0.id,
          startMilliseconds: $0.startMilliseconds,
          durationMilliseconds: $0.durationMilliseconds
        )
      }
    let text = draft.text.limitedToWords(Answer.wordLimit)
    if draft.isInTranscript, !evidence.isEmpty, !text.isEmpty {
      return Answer(text: text, isFromTranscript: true, evidence: Array(evidence))
    }
    // An answer with no Evidence of ours is not trusted, whatever it says.
    let missing = draft.isInTranscript || text.isEmpty
    return Answer(
      text: missing ? Answer.notInTranscriptText() : text, isFromTranscript: false, evidence: [])
  }

  // MARK: - Clips

  /// Cuts the part of the Recording that replays one Evidence Segment, the
  /// same stretch an Item's Evidence replays (`EvidenceReplay`).
  private func clip(
    for evidence: EvidenceSegment,
    of audio: URL?,
    transcript: [Segment],
    recordingMilliseconds: Int,
    questionID: UUID
  ) -> AnswerClip? {
    guard let audio, FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)),
      let replay = EvidenceReplay(
        evidence: Evidence(
          segmentIDs: [evidence.segmentID], timestampMilliseconds: evidence.startMilliseconds),
        segments: transcript,
        recordingMilliseconds: recordingMilliseconds)
    else { return nil }
    let file = Self.outgoingClips.appending(
      path: "\(questionID.uuidString)-\(evidence.segmentID).m4a")
    do {
      try replay.writeClip(from: audio, to: file)
      try StoragePolicy.protect(file)
      return AnswerClip(segmentID: evidence.segmentID, file: file)
    } catch {
      log.error(
        "Question \(questionID, privacy: .public): clip for segment \(evidence.segmentID) not written"
      )
      return nil
    }
  }

  /// Where clips are written; the `WatchOutbox` they are handed to removes them.
  static let outgoingClips = FileManager.default.temporaryDirectory
    .appending(path: "AnswerClips", directoryHint: .isDirectory)

  private func note(_ noteID: UUID) throws -> Note? {
    try modelContext.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })).first
  }
}

extension EngineSelection.Block {
  /// The reason as the Watch is told it, which has the words.
  fileprivate var questionFailure: QuestionFailure {
    switch self {
    case .openAIKeyNeeded: .keyNeeded
    case .openAIAgreementNeeded: .agreementNeeded
    case .openAIKeyUnreadable: .keyUnreadable
    case .appleIntelligenceUnavailable: .appleIntelligenceUnavailable
    case .onDeviceTranscriptionUnavailable: .transcriptionUnavailable
    }
  }
}

/// The iPhone's answer to a question: the reply for the Watch and the audio
/// clips of the Segments it cites, which are the receiver's to remove.
public struct QuestionResult: Sendable {
  public let reply: QuestionReply
  public let clips: [AnswerClip]

  /// The clip files by the ID of the Segment each holds.
  public var clipFiles: [Int: URL] {
    Dictionary(uniqueKeysWithValues: clips.map { ($0.segmentID, $0.file) })
  }
}

/// A short audio file holding one Evidence Segment.
public struct AnswerClip: Hashable, Sendable {
  public let segmentID: Int
  public let file: URL
}

extension String {
  /// The text with at most `limit` words; text already within the limit is
  /// returned trimmed but otherwise as written.
  fileprivate func limitedToWords(_ limit: Int) -> String {
    let words = split(whereSeparator: \.isWhitespace)
    guard words.count > limit else { return trimmingCharacters(in: .whitespacesAndNewlines) }
    return words.prefix(limit).joined(separator: " ")
  }
}
