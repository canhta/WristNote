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

  func queue(sharedFiles: URL? = nil) -> AudioImportQueue {
    AudioImportQueue(
      store: store, sharedFiles: sharedFiles,
      receive: { [received] chunk, _ in received.update { $0.append(chunk.metadata) } },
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

  /// Chunks may arrive in any order.
  var inOrder: [ChunkMetadata] { received.current.sorted { $0.sequence < $1.sequence } }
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
      transport: LocalChunkTransport(receive: { _, _ in throw CancellationError() }) { _ in },
      store: store)
    let cutShort = try await killed.start(fileName: "long")
    await source.emit(seconds: 40)

    let queue = queue()
    queue.add(try writeAudio("memo.wav", seconds: 2))
    try await waitUntil { finals.count == 2 && queue.importing == nil }

    #expect(finals.map(\.recording.fileName) == ["long", "memo"])
    #expect(finals.map(\.isPartial) == [true, false])
    #expect(finals.first?.recording.noteID == cutShort)
    #expect(inOrder.first?.durationMilliseconds == 30_000)
  }

  // MARK: - A file that stops being readable

  @Test func aFileThatStopsReadingIsKeptAsPartialAndSaid() async throws {
    let shared = try sharedFolder()
    let file = shared.appending(path: "damaged.m4a")
    _ = try ChunkEncoding.encode(
      try writeAudio("long.wav", seconds: 95), to: file,
      format: ChunkFormat(
        durationMilliseconds: 0, sampleRate: 8_000, channelCount: 1, bitRate: 16_000))
    // It opens as 95 s of audio, with a stretch in the middle that is not.
    let handle = try FileHandle(forWritingTo: file)
    try handle.seek(toOffset: handle.seekToEnd() / 2)
    try handle.write(contentsOf: Data(repeating: 0xFF, count: 10_000))
    try handle.close()
    let queue = queue(sharedFiles: shared)
    queue.add(file)

    try await waitUntil { finals.count == 1 && queue.importing == nil }

    #expect(finals.first?.isPartial == true)
    #expect(received.current.map(\.durationMilliseconds).reduce(0, +) > 30_000)
    #expect(queue.imported == finals.first?.recording.noteID)
    #expect(queue.problem == .cutShort)
    // Read again at every launch, it would fail the same way every time.
    #expect(!exists(file))
  }

  // MARK: - Shared files the app's death left

  func sharedFolder() throws -> URL {
    let folder = directory.appending(path: "shared")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  func exists(_ file: URL) -> Bool {
    FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
  }

  /// Imports `file` as an app that is killed once it has read `seconds` of it
  /// does: nothing it had open is closed.
  func importKilled(_ file: URL, afterReading seconds: Double) async throws -> UUID {
    let source = ScriptedAudioSource()
    let received = received
    let store = store
    let killed = Recorder(
      source: source, recordedOn: .imported,
      transport: LocalChunkTransport(
        receive: { chunk, _ in received.update { $0.append(chunk.metadata) } },
        acknowledge: { try store.acknowledge($0) }),
      store: store)
    let noteID = try await killed.start(
      mode: .auto, startedAt: nil, fileName: file.deletingPathExtension().lastPathComponent,
      sharedFile: AudioFileImport.fileNumber(file))
    await source.emit(seconds: seconds)
    return noteID
  }

  @Test func sharedFilesStillWaitingAtTheLastLaunchAreImportedOnce() async throws {
    let shared = try sharedFolder()
    let first = try writeAudio("shared/first.wav", seconds: 2)
    let second = try writeAudio("shared/second.wav", seconds: 2)

    let queue = queue(sharedFiles: shared)
    // The system hands over the file that launched the app, found already.
    var handedOver = 0
    queue.add(second) { handedOver += 1 }
    try await waitUntil { finals.count == 2 && queue.importing == nil }
    queue.add(first) { handedOver += 1 }

    try await waitUntil { handedOver == 2 && queue.importing == nil }
    #expect(finals.map(\.recording.fileName) == ["first", "second"])
    #expect(!exists(first) && !exists(second))
    #expect(queue.problem == nil)
  }

  /// The import cut short is not imported a second time, nor left partial: it
  /// reads on into the same Recording, and no audio is there twice.
  @Test func anImportCutShortReadsOnIntoTheSameRecording() async throws {
    let shared = try sharedFolder()
    let file = try writeAudio("shared/long.wav", seconds: 95)
    let noteID = try await importKilled(file, afterReading: 40)

    let queue = queue(sharedFiles: shared)
    try await waitUntil { finals.count == 1 && queue.importing == nil }

    #expect(Set(received.current.map(\.recording.noteID)) == [noteID])
    #expect(inOrder.map(\.sequence) == [0, 1, 2, 3])
    #expect(inOrder.map(\.startMilliseconds) == [0, 30_000, 60_000, 90_000])
    #expect(inOrder.map(\.durationMilliseconds) == [30_000, 30_000, 30_000, 5_000])
    #expect(finals.first?.isPartial == false)
    #expect(!exists(file))
  }

  /// The app died between saving the last Chunk and removing the file.
  @Test func aSharedFileWhoseRecordingIsCompleteIsNotImportedAgain() async throws {
    let shared = try sharedFolder()
    let file = try writeAudio("shared/memo.wav", seconds: 2)
    let source = ScriptedAudioSource()
    let killed = Recorder(
      source: source, recordedOn: .imported,
      transport: LocalChunkTransport(receive: { _, _ in throw CancellationError() }) { _ in },
      store: store)
    _ = try await killed.start(
      mode: .auto, startedAt: nil, fileName: "memo", sharedFile: AudioFileImport.fileNumber(file))
    await source.emit(seconds: 2)
    await killed.finish()

    let queue = queue(sharedFiles: shared)
    try await waitUntil { finals.count == 1 && !exists(file) }
    queue.add(try writeAudio("next.wav", seconds: 1))
    try await waitUntil { finals.count == 2 && queue.importing == nil }

    #expect(finals.map(\.recording.fileName) == ["memo", "next"])
  }

  /// A file that ends the app each time it is read is given up after a few
  /// launches, with what was read kept as partial.
  @Test func aSharedFileThatNeverGetsFurtherIsKeptAsPartial() async throws {
    let shared = try sharedFolder()
    let file = try writeAudio("shared/long.wav", seconds: 95)
    let noteID = try await importKilled(file, afterReading: 40)
    for _ in 0..<AudioImportQueue.maximumResumes {
      let journal = try #require(try store.journal(noteID: noteID))
      _ = try await Recorder(
        source: ScriptedAudioSource(),
        transport: LocalChunkTransport(receive: { _, _ in }) { _ in },
        store: store
      ).resume(journal)
    }

    let queue = queue(sharedFiles: shared)
    try await waitUntil { finals.count == 1 && queue.importing == nil }

    #expect(finals.first?.recording.noteID == noteID)
    #expect(finals.first?.isPartial == true)
    #expect(inOrder.map(\.durationMilliseconds) == [30_000, 10_000])
    #expect(!exists(file))
  }

  /// With no room for its audio, a shared file waits for the next launch.
  @Test func aSharedFileThatCannotBeSavedIsImportedAtTheNextLaunch() async throws {
    let shared = try sharedFolder()
    let file = try writeAudio("shared/memo.wav", seconds: 2)
    let blocked = try BlockedPath(store.directory)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o500], ofItemAtPath: store.directory.path)
    let full = queue(sharedFiles: shared)
    try await waitUntil { full.problem == .cannotSave && full.importing == nil }
    #expect(exists(file))

    try FileManager.default.setAttributes(
      [.posixPermissions: 0o700], ofItemAtPath: store.directory.path)
    try blocked.clear()
    let queue = queue(sharedFiles: shared)
    try await waitUntil { finals.count == 1 && queue.importing == nil }

    #expect(finals.first?.isPartial == false)
    #expect(!exists(file))
  }
}
