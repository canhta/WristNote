import AVFoundation
import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import TransferKit

/// An Engine that returns a scripted result, or fails, and remembers what it was given.
actor ScriptedEngine: Engine {
  enum Script {
    case result(EngineResult)
    case failure
  }

  struct Failure: Error {}

  private let script: Script
  private(set) var inputs: [EngineInput] = []

  init(_ script: Script) {
    self.script = script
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
}

/// A Destination that accepts every delivery and remembers it.
actor RecordingDestination: Destination {
  nonisolated let id = DestinationID("recording")
  private(set) var deliveries: [Delivery] = []

  func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    deliveries.append(delivery)
    return .delivered
  }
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
  static func chunks(noteID: UUID = UUID(), count: Int, mode: Mode = .auto) throws -> [Chunk] {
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
          mode: mode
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
    segments: [Int] = [0]
  ) -> ItemContent {
    ItemContent(
      kind: kind,
      text: text,
      wristText: wristText ?? text,
      owner: .me,
      due: nil,
      confidence: 0.9,
      evidence: Evidence(segmentIDs: segments, timestampMilliseconds: 0)
    )
  }

  static func draft(
    title: String = "Send the deck",
    items: [ItemContent] = [],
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
