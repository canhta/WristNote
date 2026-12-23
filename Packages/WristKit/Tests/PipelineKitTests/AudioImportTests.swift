import AVFoundation
import CaptureKit
import CryptoKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// An audio file the Wearer imports becomes one Recording and its Note, through
/// the same Recorder and pipeline as a Recording made on the iPhone (#110).
@Suite struct AudioImportTests {
  let container: ModelContainer
  let directory: URL
  let store: ChunkStore
  let pipeline: NotePipeline
  let transport: LocalChunkTransport

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
    let store = ChunkStore(directory: directory.appending(path: "imports"))
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft()) },
      destinations: []
    )
    self.store = store
    self.pipeline = pipeline
    transport = LocalChunkTransport(
      receive: { try await pipeline.receive($0, kept: $1) },
      acknowledge: { try store.acknowledge($0) })
  }

  @MainActor func notes() throws -> [Note] {
    try container.mainContext.fetch(FetchDescriptor<Note>())
  }

  /// Writes `seconds` of a tone as 16-bit PCM WAV, at CD rate in stereo.
  func writeWAV(seconds: Double, name: String = "meeting.wav") throws -> URL {
    let url = directory.appending(path: "\(UUID().uuidString)-\(name)")
    let file = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100,
        AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
      ])
    let format = file.processingFormat
    var remaining = Int(seconds * format.sampleRate)
    var written = 0
    while remaining > 0 {
      let count = min(remaining, 44_100)
      let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
      buffer.frameLength = AVAudioFrameCount(count)
      for channel in 0..<Int(format.channelCount) {
        let samples = try #require(buffer.floatChannelData?[channel])
        for frame in 0..<count {
          samples[frame] = Float(sin(2 * Double.pi * 440 * Double(written + frame) / 44_100)) * 0.2
        }
      }
      try file.write(from: buffer)
      written += count
      remaining -= count
    }
    return url
  }

  func digest(_ url: URL) throws -> SHA256.Digest {
    SHA256.hash(data: try Data(contentsOf: url))
  }

  @Test @MainActor func aFileBecomesOneImportedRecordingAndItsNote() async throws {
    let file = try writeWAV(seconds: 70)
    let before = try digest(file)
    let recordedAt = Date(timeIntervalSince1970: 1_800_000_000)

    let noteID = try await AudioFileImport.record(
      file, recordedAt: recordedAt, transport: transport, store: store)

    try await waitUntil { (try? notes())?.first?.status == .ready }
    let note = try #require(try notes().first)
    #expect(note.id == noteID)
    #expect(note.source == .imported)
    #expect(note.recordedAt == recordedAt)
    #expect(note.isPartial == false)
    #expect(note.recording?.chunkSequences == [0, 1, 2])
    #expect((69_900...70_100).contains(note.recording?.durationMilliseconds ?? 0))
    // The original is read, never moved or changed.
    #expect(try digest(file) == before)
    // The pipeline has the audio, so nothing waits in the import store.
    try await waitUntil {
      (try? FileManager.default.contentsOfDirectory(
        atPath: store.directory.appending(path: noteID.uuidString).path()))?.isEmpty ?? true
    }
  }

  /// The Wearer finds the file they imported by its name: it names the Note
  /// until the Note is written, which then gives its own title.
  @Test @MainActor func anImportedNoteIsNamedByItsFileUntilItIsWritten() async throws {
    let waiting = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "waiting")),
      audioDirectory: directory.appending(path: "audio"),
      engine: needsKey,
      destinations: []
    )
    let transport = LocalChunkTransport(
      receive: { try await waiting.receive($0, kept: $1) },
      acknowledge: { try store.acknowledge($0) })
    let file = try writeWAV(seconds: 2, name: "Board review.wav")

    _ = try await AudioFileImport.record(
      file, recordedAt: nil, transport: transport, store: store)

    try await waitUntil { (try? notes())?.first?.status == .queued }
    let note = try #require(try notes().first)
    #expect(note.title.hasSuffix("Board review"))
    #expect(!note.title.hasSuffix(".wav"))
  }

  @Test @MainActor func aWrittenImportedNoteHasItsOwnTitle() async throws {
    let file = try writeWAV(seconds: 2, name: "Board review.wav")

    _ = try await AudioFileImport.record(
      file, recordedAt: nil, transport: transport, store: store)

    try await waitUntil { (try? notes())?.first?.status == .ready }
    #expect(try notes().first?.title == Fixture.draft().title)
  }

  /// Voice Memos and most call apps write AAC in an .m4a file.
  @Test @MainActor func anAACFileImportsToo() async throws {
    let file = directory.appending(path: "\(UUID().uuidString)-memo.m4a")
    try Fixture.writeTone(to: file, milliseconds: 2_000)

    _ = try await AudioFileImport.record(
      file, recordedAt: nil, transport: transport, store: store)

    try await waitUntil { (try? notes())?.first?.status == .ready }
    let note = try #require(try notes().first)
    #expect((1_900...2_100).contains(note.recording?.durationMilliseconds ?? 0))
  }

  @Test @MainActor func importReportsHowFarItHasRead() async throws {
    let file = try writeWAV(seconds: 5)
    let seen = Mutex<[AudioFileImport.Progress]>([])

    _ = try await AudioFileImport.record(
      file, recordedAt: nil, transport: transport, store: store,
      progress: { progress in seen.withLock { $0.append(progress) } })

    let fractions = seen.withLock { $0.map(\.fraction) }
    #expect(fractions == fractions.sorted())
    #expect(fractions.last == 1)
    #expect(seen.withLock { $0.last?.total } == .seconds(5))
  }

  /// A cancel ends the import as cancelled wherever it lands, part way or
  /// as the last of the file is read; deleting the Note then leaves nothing
  /// behind. The progress hook cancels the import itself, so the point is
  /// exact whatever the load.
  @Test(arguments: [0.05, 1.0])
  @MainActor func aCancelledImportIsRemovedCleanly(cancelAt: Double) async throws {
    let file = try writeWAV(seconds: 120)
    let importTask = Mutex<Task<UUID, any Error>?>(nil)
    let transport = transport
    let store = store
    // A Task made on the main actor runs only once this test suspends, so
    // the hook always finds it.
    let task = Task {
      try await AudioFileImport.record(
        file, recordedAt: nil, transport: transport, store: store,
        progress: { progress in
          if progress.fraction >= cancelAt { importTask.withLock { $0?.cancel() } }
        })
    }
    importTask.withLock { $0 = task }

    let noteID: UUID
    do {
      _ = try await task.value
      Issue.record("The import finished although it was cancelled")
      return
    } catch AudioFileImport.ImportError.cancelled(let id) {
      noteID = id
    }
    try await pipeline.delete(noteID: noteID)

    try await waitUntil {
      (try? FileManager.default.contentsOfDirectory(
        atPath: store.directory.appending(path: noteID.uuidString).path()))?.isEmpty ?? true
    }
    #expect(try notes().isEmpty)
  }

  @Test @MainActor func aFileThatIsNotAudioIsRefusedWithNoNote() async throws {
    let file = directory.appending(path: "\(UUID().uuidString)-notes.m4a")
    try Data("not audio".utf8).write(to: file)

    await #expect(throws: AudioFileImport.ImportError.unreadable) {
      try await AudioFileImport.record(
        file, recordedAt: nil, transport: transport, store: store)
    }
    #expect(try notes().isEmpty)
  }

  @Test @MainActor func anEmptyFileIsRefusedWithNoNote() async throws {
    let file = try writeWAV(seconds: 0, name: "empty.wav")

    await #expect(throws: AudioFileImport.ImportError.empty) {
      try await AudioFileImport.record(
        file, recordedAt: nil, transport: transport, store: store)
    }
    #expect(try notes().isEmpty)
  }
}
