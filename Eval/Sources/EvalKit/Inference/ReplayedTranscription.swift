import CryptoKit
import EngineKit
import Foundation
import NoteKit

/// The transcriptions the cassettes hold, by Recording, so a run can skip
/// transcription (`--transcription replay`).
public enum ReplayedTranscription {
  /// What one Recording was heard as, and the audio that was billed for it.
  public struct Recording: Hashable, Sendable {
    public let segments: [Segment]
    public let audioSeconds: Double

    public init(segments: [Segment], audioSeconds: Double) {
      self.segments = segments
      self.audioSeconds = audioSeconds
    }
  }

  /// Every dev fixture's first recorded take, by its note ID
  /// (`Evaluation.noteID(forRecording:)`).
  public static func load(from folder: URL) throws -> [UUID: Recording] {
    var recordings: [UUID: Recording] = [:]
    for cassette in try Cassette.load(folder: folder) {
      guard case .recorded(let made, _)? = cassette.takes.first?.outcome else { continue }
      recordings[Evaluation.noteID(forRecording: cassette.fixture)] = Recording(
        segments: made.draft.segments, audioSeconds: made.usage.audioSeconds)
    }
    return recordings
  }
}

/// An Engine that skips transcription: it extracts the Note from the
/// transcription a cassette recorded for the Recording, with the inner
/// Engine's own route, prompt and model. What it measures is extraction, not
/// transcription.
public struct ReplayEngine: Engine {
  public let inner: any Engine
  public let transcripts: [UUID: ReplayedTranscription.Recording]

  public init(inner: any Engine, transcripts: [UUID: ReplayedTranscription.Recording]) {
    self.inner = inner
    self.transcripts = transcripts
  }

  public func makeNote(from input: EngineInput) async throws -> EngineResult {
    guard let recording = transcripts[input.noteID] else {
      throw InferenceError.noRecordedTranscription
    }
    let extracted = try await inner.extractNote(from: recording.segments, input: input)
    return EngineResult(
      draft: extracted.draft,
      usage: Usage(
        audioSeconds: recording.audioSeconds, tokensByModel: extracted.usage.tokensByModel))
  }

  public func extractNote(from transcript: [Segment], input: EngineInput) async throws
    -> EngineResult
  {
    try await inner.extractNote(from: transcript, input: input)
  }

  public func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
    try await inner.writeSections(input)
  }

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    try await inner.answer(input)
  }
}

extension Evaluation {
  /// The note ID a Recording is run under: the same every time, so a replayed
  /// run finds the transcription a cassette recorded for it. `name` is the
  /// folder of the Recording's audio.
  public static func noteID(forRecording name: String) -> UUID {
    var bytes = Array(SHA256.hash(data: Data("wristnote-eval:\(name)".utf8)).prefix(16))
    bytes[6] = (bytes[6] & 0x0F) | 0x50
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(
      uuid: (
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8],
        bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
      ))
  }
}
