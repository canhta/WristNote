import AVFoundation
import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import TestScratch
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
  /// What each `writeSections` call returns in turn; once it runs out, one
  /// line under each heading the Template asks for, or under one of its own
  /// for a Template of instructions alone.
  private var sectionScripts: [SectionsScript]
  private(set) var inputs: [EngineInput] = []
  private(set) var questions: [QuestionInput] = []
  /// Every transcript `extractNote` was given, with its input.
  private(set) var extractions: [(transcript: [Segment], input: EngineInput)] = []
  /// Every summary pass asked for.
  private(set) var sectionInputs: [SectionsInput] = []
  private var gate: Gate?

  init(
    _ script: Script, answers: AnswerScript = .failure(Failure()),
    sections: [SectionsScript] = []
  ) {
    self.script = script
    self.answerScript = answers
    self.sectionScripts = sections
  }

  /// Holds every later `makeNote` and `writeSections` call at `gate`.
  func hold(at gate: Gate) {
    self.gate = gate
  }

  /// What one `writeSections` call does: return these, or throw.
  enum SectionsScript {
    case result(SectionsResult)
    case failure
  }

  /// What a summary pass costs when the script does not say.
  static let sectionsUsage = Usage(
    audioSeconds: 0, tokensByModel: ["model": TokenUsage(input: 4, cachedInput: 0, output: 2)])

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
    await gate?.pass()
    switch script {
    case .result(let result): return result
    case .failure: throw Failure()
    }
  }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    extractions.append((transcript, input))
    switch script {
    case .result(let result):
      let draft = result.draft
      return EngineResult(
        draft: NoteDraft(
          title: draft.title, oneLiner: draft.oneLiner, mode: draft.mode, items: draft.items,
          segments: transcript, flags: draft.flags, sections: draft.sections),
        usage: Usage(audioSeconds: 0, tokensByModel: result.usage.tokensByModel))
    case .failure: throw Failure()
    }
  }

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
    sectionInputs.append(input)
    await gate?.pass()
    guard !sectionScripts.isEmpty else {
      let headings = input.template.sections.map(\.heading)
      return SectionsResult(
        sections: (headings.isEmpty ? ["Summary"] : headings).map {
          NoteSection(heading: $0, text: "- About \($0).")
        },
        usage: Self.sectionsUsage)
    }
    switch sectionScripts.removeFirst() {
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

/// Stands in for the Watch: remembers every ready Note sent to it, every
/// status reported and every delivery result.
final class FakeWatch: WatchDelivery {
  private let state = Mutex<
    (notes: [Delivery], statuses: [WatchNote], results: [DeliveryResult], deleted: [UUID])
  >(([], [], [], []))

  var notes: [Delivery] { state.withLock { $0.notes } }
  var statuses: [NoteStatus] { state.withLock { $0.statuses.map(\.status) } }
  var reports: [WatchNote] { state.withLock { $0.statuses } }
  var results: [DeliveryResult] { state.withLock { $0.results } }
  var deleted: [UUID] { state.withLock { $0.deleted } }

  func send(_ note: Delivery) async { state.withLock { $0.notes.append(note) } }
  func report(_ status: WatchNote) { state.withLock { $0.statuses.append(status) } }
  func report(_ result: DeliveryResult) { state.withLock { $0.results.append(result) } }
  func reportDeleted(_ noteID: UUID) { state.withLock { $0.deleted.append(noteID) } }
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
    let url = TestScratch.path("PipelineKitTests")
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
          recording: RecordingStart(noteID: noteID, mode: mode, startedAt: startedAt),
          sequence: sequence, startMilliseconds: sequence * chunkMilliseconds,
          durationMilliseconds: chunkMilliseconds, isFinal: sequence == count - 1),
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
    startedAt: Date = .now,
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
          recording: RecordingStart(
            noteID: noteID, mode: mode, noticeGiven: noticeGiven, startedAt: startedAt),
          sequence: sequence, startMilliseconds: start, durationMilliseconds: duration,
          isFinal: sequence == count - 1,
          marks: marks.filter { (start..<start + duration).contains($0) }),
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
      evidence: Evidence(segmentIDs: segments, timestampMilliseconds: timestampMilliseconds),
      quote: text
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

/// Stands in for the notification center: what is shown, in the order
/// posted, with a repost replacing the one of the same identifier.
final class FakeNotifier: NoteNotifier {
  private let state = Mutex<(posted: [NoteNotificationContent], shown: [String])>(([], []))

  /// Every notification posted, repeats included.
  var posted: [NoteNotificationContent] { state.withLock { $0.posted } }
  /// The identifiers shown now.
  var shown: [String] { state.withLock { $0.shown } }

  func post(_ notification: NoteNotificationContent) async {
    state.withLock {
      $0.posted.append(notification)
      $0.shown.removeAll { $0 == notification.identifier }
      $0.shown.append(notification.identifier)
    }
  }

  func remove(_ identifiers: [String]) async {
    state.withLock { $0.shown.removeAll { identifiers.contains($0) } }
  }
}

/// Stands in for the network: the test reports each path change and waits
/// for the scheduler to act on it.
final class FakeNetworkPath: NetworkPath {
  private let changed = Mutex<(@Sendable (Bool) async -> Void)?>(nil)

  func start(_ changed: @escaping @Sendable (Bool) async -> Void) {
    self.changed.withLock { $0 = changed }
  }

  func report(isSatisfied: Bool) async {
    let changed = self.changed.withLock { $0 }
    await changed?(isSatisfied)
  }
}

/// Stands in for the system's background runs: remembers every request,
/// nil for a withdrawn one.
final class FakeBackgroundRuns: BackgroundRuns {
  private let state = Mutex<[Date?]>([])

  var requests: [Date?] { state.withLock { $0 } }

  func request(at date: Date?) async {
    state.withLock { $0.append(date) }
  }
}

/// No Engine: the Wearer has not saved a key.
@Sendable func needsKey() throws(EngineSelection.Block) -> any Engine { throw .openAIKeyNeeded }

/// What `engine` gives, or the missing key while it gives none.
func orNeedsKey(
  _ engine: @escaping @Sendable () -> (any Engine)?
) -> @Sendable () throws(EngineSelection.Block) -> any Engine {
  { () throws(EngineSelection.Block) in
    guard let engine = engine() else { throw .openAIKeyNeeded }
    return engine
  }
}
