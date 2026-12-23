import AVFoundation
import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

@testable import CaptureKit

/// Several files added at once import one after another (#110), each whole,
/// and one that is cancelled takes nothing with it.
@MainActor @Suite struct AudioImportQueueTests {
  let directory: URL
  let store: ChunkStore
  let received = Changeable<[ChunkMetadata]>([])
  let deleted = Changeable<[UUID]>([])

  init() throws {
    directory = try TestScratch.directory("AudioImportQueueTests")
    store = ChunkStore(directory: directory.appending(path: "imports"))
  }

  func queue() -> AudioImportQueue {
    AudioImportQueue(
      store: store,
      receive: { [received] chunk in received.current.append(chunk.metadata) },
      delete: { [deleted] noteID in deleted.current.append(noteID) })
  }

  /// Writes `seconds` of a tone, so a long file spans several Chunks.
  func writeAudio(_ name: String, seconds: Int) throws -> URL {
    let url = directory.appending(path: name)
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
    let file = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8_000, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
      ])
    let frames = AVAudioFrameCount(seconds * 8_000)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
    buffer.frameLength = frames
    let samples = try #require(buffer.floatChannelData?[0])
    for frame in 0..<Int(frames) { samples[frame] = Float(sin(Double(frame) / 3)) * 0.2 }
    try file.write(from: buffer)
    return url
  }

  func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<3_000 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(condition())
  }

  var finals: [ChunkMetadata] { received.current.filter(\.isFinal) }

  @Test func filesAddedAtOnceImportOneAfterAnother() async throws {
    let queue = queue()
    var finished: [String] = []
    for (name, seconds) in [("first.wav", 95), ("second.wav", 35), ("third.wav", 2)] {
      queue.add(try writeAudio(name, seconds: seconds)) { finished.append(name) }
    }

    try await waitUntil { finals.count == 3 && queue.importing == nil }

    #expect(finished == ["first.wav", "second.wav", "third.wav"])
    // No Chunk of one file falls among another's.
    #expect(
      received.current.map(\.recording.fileName) == [
        "first", "first", "first", "first", "second", "second", "third",
      ])
    #expect(queue.imported == finals.last?.recording.noteID)
    #expect(queue.fraction == nil)
    #expect(queue.problem == nil)
  }

  @Test func cancelStopsTheFileBeingImportedAndTheNextStillImports() async throws {
    let queue = queue()
    var finished: [String] = []
    for name in ["first.wav", "second.wav", "third.wav"] {
      queue.add(try writeAudio(name, seconds: 40)) { finished.append(name) }
    }
    while queue.importing != "second.wav" { await Task.yield() }

    queue.cancel()

    try await waitUntil { finished.count == 3 && finals.count == 2 }
    #expect(finals.map(\.recording.fileName) == ["first", "third"])
    #expect(deleted.current.count == 1)
    #expect(!finals.map(\.recording.noteID).contains(deleted.current[0]))
    #expect(queue.imported == finals.last?.recording.noteID)
  }

  @Test func aFileThatFailsIsSaidAfterTheNextOneImports() async throws {
    let queue = queue()
    let notAudio = directory.appending(path: "notes.m4a")
    try Data("not audio".utf8).write(to: notAudio)
    queue.add(notAudio)
    queue.add(try writeAudio("memo.wav", seconds: 2))

    try await waitUntil { finals.count == 1 && queue.importing == nil }

    #expect(queue.problem == .unreadable)
  }

  /// The app was killed during an import: it is kept as partial, and a file
  /// shared at the relaunch is not taken for one cut short.
  @Test func anImportCutShortIsRecoveredBeforeTheNextFile() async throws {
    let source = ScriptedAudioSource()
    let killed = Recorder(
      source: source, recordedOn: .imported,
      transport: LocalChunkTransport(receive: { _ in throw CancellationError() }) { _ in },
      store: store)
    let cutShort = try await killed.start(fileName: "long")
    await source.emit(seconds: 40)

    let queue = queue()
    queue.add(try writeAudio("memo.wav", seconds: 2))
    try await waitUntil { finals.count == 2 && queue.importing == nil }

    #expect(finals.map(\.recording.fileName) == ["long", "memo"])
    #expect(finals.map(\.isPartial) == [true, false])
    #expect(finals.first?.recording.noteID == cutShort)
    #expect(received.current.first?.durationMilliseconds == 30_000)
  }
}
