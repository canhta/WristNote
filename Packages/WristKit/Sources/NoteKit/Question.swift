import Foundation

/// The Wearer's question about one Note, dictated on the Watch.
public struct Question: Codable, Hashable, Sendable {
  /// The longest question the iPhone reads; dictation can run on.
  public static let characterLimit = 500

  public var questionID: UUID
  public var noteID: UUID
  public var text: String

  public init(questionID: UUID = UUID(), noteID: UUID, text: String) {
    self.questionID = questionID
    self.noteID = noteID
    self.text = text
  }
}

/// What the iPhone sends back for one `Question`.
public struct QuestionReply: Codable, Hashable, Sendable {
  public var questionID: UUID
  public var noteID: UUID
  public var outcome: QuestionOutcome

  public init(questionID: UUID, noteID: UUID, outcome: QuestionOutcome) {
    self.questionID = questionID
    self.noteID = noteID
    self.outcome = outcome
  }
}

public enum QuestionOutcome: Codable, Hashable, Sendable {
  case answered(Answer)
  case failed(QuestionFailure)
}

/// Why a question got no answer.
public enum QuestionFailure: String, CaseIterable, Codable, Hashable, Sendable {
  /// The Note is unknown to the iPhone or not made yet.
  case noteNotReady
  /// Nothing can write the answer until the Wearer saves an OpenAI key.
  case keyNeeded
  /// The saved key waits for the Wearer to agree to what is sent now.
  case agreementNeeded
  /// The iPhone could not read the saved key.
  case keyUnreadable
  /// The Wearer chose Apple Intelligence, which can't write now.
  case appleIntelligenceUnavailable
  /// The Wearer chose on-device transcription, which the iPhone can't do.
  case transcriptionUnavailable
  /// The Wearer has Writing set to Transcript Only, so nothing answers.
  case writingIsOff
  /// The Engine could not be reached; asking again later may work.
  case offline
  case failed
}

/// A short answer drawn only from one Note's transcript.
public struct Answer: Codable, Hashable, Sendable {
  public static let wordLimit = 60
  /// What the Wearer reads when the transcript does not hold the answer and
  /// the Engine did not say so itself.
  public static func notInTranscriptText(in locale: Locale = .current) -> String {
    localized("That isn’t in this Note.", table: "WearerWords", in: locale)
  }
  /// The most Evidence Segments an answer carries.
  public static let evidenceLimit = 3

  public var text: String
  /// False when the transcript does not hold the answer; there is no Evidence then.
  public var isFromTranscript: Bool
  public var evidence: [EvidenceSegment]

  public init(text: String, isFromTranscript: Bool, evidence: [EvidenceSegment]) {
    self.text = text
    self.isFromTranscript = isFromTranscript
    self.evidence = evidence
  }
}

/// One Segment an answer cites, placed in the original Recording audio.
public struct EvidenceSegment: Codable, Hashable, Sendable, Identifiable {
  public var segmentID: Int
  public var startMilliseconds: Int
  public var durationMilliseconds: Int

  public var id: Int { segmentID }

  public init(segmentID: Int, startMilliseconds: Int, durationMilliseconds: Int) {
    self.segmentID = segmentID
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
  }
}
