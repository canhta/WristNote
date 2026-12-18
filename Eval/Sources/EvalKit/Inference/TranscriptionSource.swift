import Foundation

/// Where the transcript a run extracts from comes from (`--transcription`).
public enum TranscriptionSource: String, CaseIterable, Codable, Sendable {
  /// The Engine transcribes the audio: the only source that measures
  /// transcription, and the only one valid for a transcription decision.
  case live
  /// The transcription the dev cassettes recorded for the Recording.
  case replay
  /// The fixture's reference transcript, written by people: extraction alone
  /// is measured, with no audio heard. Valid on golden for extraction, prompt
  /// and model decisions (ADR-0008).
  case reference
}

public enum InferenceError: Error, Equatable, CustomStringConvertible, Sendable {
  /// A replayed run met a Recording no cassette has a transcription for.
  case noRecordedTranscription

  public var description: String {
    switch self {
    case .noRecordedTranscription:
      "no cassette holds a transcription of this Recording: record it with `eval record` first"
    }
  }
}
