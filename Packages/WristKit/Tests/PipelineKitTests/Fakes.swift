import AVFoundation
import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import TransferKit

@testable import PipelineKit

/// An Engine that returns a scripted result, or fails, and remembers what it was given.
actor ScriptedEngine: Engine {
  enum Script {
    case result(EngineResult)
    case failure
  }

  struct Failure: Error {}

  private let script: Script
  private let answerScript: AnswerScript
  private(set) var inputs: [EngineInput] = []
  private(set) var questions: [QuestionInput] = []

  init(_ script: Script, answers: AnswerScript = .failure(Failure())) {
    self.script = script
    self.answerScript = answers
  }

  /// What `answer` does: reply with a scripted draft, or throw.
  enum AnswerScript {
    case draft(AnswerDraft)
    case failure(any Error)
  }

  init(draft: NoteDraft) {
    self.init(
      .result(EngineResult(draft: draft, usage: Usage(audioSeconds: 1, tokensByModel: [:]))))
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    inputs.append(input)
    switch script {
    case .result(let result): return result
    case .failure: throw Failure()
    }
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    questions.append(input)
    switch answerScript {
    case .draft(let draft):
      return AnswerResult(
        draft: draft,
        usage: Usage(
          audioSeconds: 0,
          tokensByModel: ["gpt-5.4-mini": TokenUsage(input: 100, cachedInput: 0, output: 20)]))
    case .failure(let error): throw error
    }
  }
}

/// A Destination that accepts every delivery and remembers it.
actor RecordingDestination: Destination {
  nonisolated let id = DestinationID("recording")
  nonisolated let title = "Recording"
  private(set) var deliveries: [Delivery] = []

  func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    deliveries.append(delivery)
    return .delivered
  }
}

/// Stands in for the Watch: remembers every ready Note sent to it and every
/// status reported.
final class FakeWatch: WatchDelivery {
  private let state = Mutex<(notes: [Delivery], statuses: [WatchNote])>(([], []))

  var notes: [Delivery] { state.withLock { $0.notes } }
  var statuses: [NoteStatus] { state.withLock { $0.statuses.map(\.status) } }
  var reports: [WatchNote] { state.withLock { $0.statuses } }

  func send(_ note: Delivery) async { state.withLock { $0.notes.append(note) } }
  func report(_ status: WatchNote) { state.withLock { $0.statuses.append(status) } }
}

enum Fixture {
  static let chunkMilliseconds = 200

  static func container() throws -> ModelContainer {
    try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
  }

  static func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appending(path: "PipelineKitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// Writes `count` Chunks of a short tone for one Recording, the last one final.
  static func chunks(
    noteID: UUID = UUID(), count: Int, mode: Mode = .auto, startedAt: Date = .now
  ) throws -> [Chunk] {
    let folder = try directory()
    return try (0..<count).map { sequence in
      let file = folder.appending(path: "\(sequence).m4a")
      try writeTone(to: file, milliseconds: chunkMilliseconds)
      return Chunk(
        metadata: ChunkMetadata(
          noteID: noteID,
          sequence: sequence,
          startMilliseconds: sequence * chunkMilliseconds,
          durationMilliseconds: chunkMilliseconds,
          isFinal: sequence == count - 1,
          mode: mode,
          startedAt: startedAt
        ),
        file: file
      )
    }
  }

  static func writeTone(to url: URL, milliseconds: Int) throws {
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: 16_000,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: 32_000,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    let format = file.processingFormat
    let frames = AVAudioFrameCount(format.sampleRate * Double(milliseconds) / 1000)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
      let samples = buffer.floatChannelData?[0]
    else { throw CocoaError(.fileWriteUnknown) }
    buffer.frameLength = frames
    for frame in 0..<Int(frames) {
      samples[frame] = Float(sin(2 * Double.pi * 440 * Double(frame) / format.sampleRate)) * 0.2
    }
    try file.write(from: buffer)
  }

  /// Writes `milliseconds` of AAC audio that is a loud tone wherever
  /// `speech(ms)` is true and faint noise elsewhere, `ms` counted from
  /// `startMilliseconds` so consecutive Chunks continue one pattern.
  static func writeSpeech(
    to url: URL,
    milliseconds: Int,
    startMilliseconds: Int = 0,
    speech: (Int) -> Bool
  ) throws {
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: 16_000,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: 32_000,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    let format = file.processingFormat
    let samplesPerMillisecond = Int(format.sampleRate) / 1000
    let blockMilliseconds = 1000
    var noise: UInt32 = 12_345
    var written = 0
    while written < milliseconds {
      let blockLength = min(blockMilliseconds, milliseconds - written)
      let frames = AVAudioFrameCount(blockLength * samplesPerMillisecond)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
        let samples = buffer.floatChannelData?[0]
      else { throw CocoaError(.fileWriteUnknown) }
      buffer.frameLength = frames
      for frame in 0..<Int(frames) {
        let sample = (startMilliseconds + written) * samplesPerMillisecond + frame
        if speech(sample / samplesPerMillisecond) {
          samples[frame] =
            Float(sin(2 * Double.pi * 440 * Double(sample) / format.sampleRate)) * 0.2
        } else {
          noise = noise &* 1_664_525 &+ 1_013_904_223
          samples[frame] = (Float(noise >> 8) / Float(1 << 24) - 0.5) * 0.001
        }
      }
      try file.write(from: buffer)
      written += blockLength
    }
  }

  /// One Recording's Chunks of `chunkMilliseconds` each, following `speech`.
  static func speechChunks(
    milliseconds: Int,
    chunkMilliseconds: Int = 30_000,
    mode: Mode = .meeting,
    marks: [Int] = [],
    noticeGiven: Bool = false,
    speech: @escaping (Int) -> Bool
  ) throws -> [Chunk] {
    let noteID = UUID()
    let folder = try directory()
    let count = (milliseconds + chunkMilliseconds - 1) / chunkMilliseconds
    return try (0..<count).map { sequence in
      let start = sequence * chunkMilliseconds
      let duration = min(chunkMilliseconds, milliseconds - start)
      let file = folder.appending(path: "\(sequence).m4a")
      try writeSpeech(
        to: file, milliseconds: duration, startMilliseconds: start, speech: speech)
      return Chunk(
        metadata: ChunkMetadata(
          noteID: noteID,
          sequence: sequence,
          startMilliseconds: start,
          durationMilliseconds: duration,
          isFinal: sequence == count - 1,
          mode: mode,
          marks: marks.filter { (start..<start + duration).contains($0) },
          noticeGiven: noticeGiven
        ),
        file: file
      )
    }
  }

  /// An AAC file with no audio in it, as the Watch writes to close a Recording.
  static func writeEmptyAudio(to url: URL) throws {
    _ = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 16_000,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
      ])
  }

  static func segment(_ id: Int, _ text: String = "Words.") -> Segment {
    Segment(id: id, startMilliseconds: id * 1000, durationMilliseconds: 1000, text: text)
  }

  static func item(
    _ kind: ItemKind,
    _ text: String,
    wristText: String? = nil,
    owner: Owner = .me,
    due: SpokenDate? = nil,
    confidence: Double = 0.9,
    segments: [Int] = [0],
    timestampMilliseconds: Int = 0
  ) -> DraftItem {
    DraftItem(
      kind: kind,
      text: text,
      wristText: wristText ?? text,
      owner: owner,
      due: due,
      confidence: confidence,
      evidence: Evidence(segmentIDs: segments, timestampMilliseconds: timestampMilliseconds)
    )
  }

  static func draft(
    title: String = "Send the deck",
    items: [DraftItem] = [],
    segments: [Segment] = [segment(0)]
  ) -> NoteDraft {
    NoteDraft(
      title: title,
      oneLiner: "One line.",
      mode: .memo,
      items: items,
      segments: segments
    )
  }
}

/// A value the test changes while a pipeline reads it, such as the wall clock.
final class Changeable<Value: Sendable>: Sendable {
  private let value: Mutex<Value>

  init(_ value: Value) {
    self.value = Mutex(value)
  }

  var current: Value {
    get { value.withLock { $0 } }
    set { value.withLock { $0 = newValue } }
  }
}
