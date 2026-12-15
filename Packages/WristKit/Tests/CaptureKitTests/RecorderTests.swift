import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Synchronization
import Testing
import TransferKit
import WristKitTestSupport

final class WallClock: Sendable {
  private let value: Mutex<Date>

  init(_ date: Date) { value = Mutex(date) }

  var current: Date {
    get { value.withLock { $0 } }
    set { value.withLock { $0 = newValue } }
  }
}

@Suite(.timeLimit(.minutes(1)))
struct RecorderTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let clock = TestClock()
  let store: ChunkStore
  let recorder: Recorder

  init() {
    store = ChunkStore(
      directory: FileManager.default.temporaryDirectory
        .appending(path: "RecorderTests-\(UUID().uuidString)")
    )
    recorder = Recorder(source: source, transport: transport, store: store, clock: clock)
  }

  /// Stops the Recording and lets the 3-second Undo window run out.
  func stopAndLetUndoExpire() async -> Chunk {
    await recorder.stop()
    clock.advance(by: .seconds(3))
    return await transport.finalChunk()
  }

  @Test func chunksAreRotatedEveryThirtySecondsWithNoGap() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 75)
    _ = await stopAndLetUndoExpire()

    let chunks = transport.sent
    #expect(chunks.map(\.metadata.sequence) == [0, 1, 2])
    #expect(chunks.map(\.metadata.startMilliseconds) == [0, 30_000, 60_000])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [30_000, 30_000, 15_000])
    #expect(chunks.map(\.metadata.isFinal) == [false, false, true])
    #expect(
      chunks.allSatisfy {
        $0.metadata.recording.noteID == noteID && $0.metadata.recording.mode == .meeting
      })
  }

  @Test func everyChunkCarriesTheWallClockTimeTheRecordingStarted() async throws {
    let startedAt = Date(timeIntervalSince1970: 1_800_000_000)
    let wallClock = WallClock(startedAt)
    let dated = Recorder(
      source: source, transport: transport, store: store, clock: clock,
      now: { wallClock.current })
    _ = try await dated.start(mode: .meeting)
    wallClock.current = startedAt.addingTimeInterval(40)
    await source.emit(seconds: 75)
    await dated.stop()
    clock.advance(by: .seconds(3))
    _ = await transport.finalChunk()

    #expect(transport.sent.count == 3)
    #expect(transport.sent.allSatisfy { $0.metadata.recording.startedAt == startedAt })
  }

  @Test func eachChunkIsAPlayableMonoSixteenKilohertzAACFile() async throws {
    _ = try await recorder.start(mode: .auto)
    await source.emit(seconds: 45)
    _ = await stopAndLetUndoExpire()

    let lengths = try transport.sent.map { chunk in
      let file = try AVAudioFile(forReading: chunk.file)
      #expect(file.fileFormat.settings[AVFormatIDKey] as? UInt32 == kAudioFormatMPEG4AAC)
      #expect(file.fileFormat.sampleRate == 16_000)
      #expect(file.fileFormat.channelCount == 1)
      return Int(file.length)
    }
    #expect(lengths.count == 2)
    #expect(abs(lengths[0] - 480_000) <= 2_048)
    #expect(abs(lengths[1] - 240_000) <= 2_048)
  }

  @Test func theFinalChunkEndsWhereTheWearerStopped() async throws {
    _ = try await recorder.start(mode: .memo)
    await source.emit(seconds: 10)
    await recorder.stop()
    await source.emit(seconds: 2)
    clock.advance(by: .seconds(3))
    let final = await transport.finalChunk()

    #expect(transport.sent == [final])
    #expect(final.metadata.sequence == 0)
    #expect(final.metadata.durationMilliseconds == 10_000)
    #expect(await recorder.phase == .idle)
    #expect(await source.isRunning == false)
  }

  @Test func nothingIsFinalWhileTheUndoWindowIsOpen() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 5)
    await recorder.stop()
    clock.advance(by: .milliseconds(2_999))

    #expect(transport.sent.isEmpty)
    #expect(await source.isRunning)
  }

  @Test func undoWithinThreeSecondsResumesTheSameRecording() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 20)
    await recorder.stop()
    await source.emit(seconds: 1)
    clock.advance(by: .milliseconds(2_900))
    #expect(await recorder.undo())
    #expect(await recorder.phase == .recording(noteID: noteID))
    await source.emit(seconds: 31)
    _ = await stopAndLetUndoExpire()

    let chunks = transport.sent
    #expect(chunks.allSatisfy { $0.metadata.recording.noteID == noteID })
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(chunks.map(\.metadata.startMilliseconds) == [0, 30_000])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [30_000, 22_000])
    #expect(chunks.map(\.metadata.isFinal) == [false, true])
  }

  @Test func undoAfterThreeSecondsDoesNothing() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 5)
    _ = await stopAndLetUndoExpire()

    #expect(await recorder.undo() == false)
    #expect(await recorder.phase == .idle)
    #expect(transport.sent.count == 1)
  }

  @Test func stoppingOnAChunkBoundaryMarksTheLastFullChunkFinal() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 60)
    _ = await stopAndLetUndoExpire()

    #expect(transport.sent.map(\.metadata.durationMilliseconds) == [30_000, 30_000])
    #expect(transport.sent.map(\.metadata.isFinal) == [false, true])
  }

  @Test func noChunkIsDeletedUntilTheTransportAcknowledgesIt() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 65)
    _ = await stopAndLetUndoExpire()
    let chunks = transport.sent
    let exists = { (chunk: Chunk) in
      FileManager.default.fileExists(atPath: chunk.file.path(percentEncoded: false))
    }
    #expect(chunks.count == 3)
    #expect(chunks.allSatisfy(exists))

    try store.acknowledge(ChunkKey(noteID: noteID, sequence: 1))

    #expect(chunks.map(exists) == [true, false, true])
  }

  @Test func aSecondRecordingCannotStartWhileOneIsRunning() async throws {
    let noteID = try await recorder.start()
    await #expect(throws: Recorder.RecorderError.alreadyRecording) {
      try await recorder.start()
    }
    #expect(await recorder.phase == .recording(noteID: noteID))
  }

  @Test func aMicrophoneThatWillNotStartLeavesNoRecordingBehind() async throws {
    let recorder = Recorder(
      source: ScriptedAudioSource(failsToStart: true), transport: transport, store: store,
      clock: clock)
    await #expect(throws: ScriptedAudioSource.StartFailure.self) {
      try await recorder.start()
    }
    #expect(await recorder.phase == .idle)
    let leftovers = try FileManager.default.subpathsOfDirectory(
      atPath: store.directory.path(percentEncoded: false)
    ).filter { $0.hasSuffix(".m4a") || $0.hasSuffix(".caf") }
    #expect(leftovers.isEmpty)
  }

  @Test func aRecordingWhoseMicrophoneWillNotStartIsNotRecoveredAfterARelaunch() async throws {
    let failing = Recorder(
      source: ScriptedAudioSource(failsToStart: true), transport: transport, store: store,
      clock: clock)
    await #expect(throws: ScriptedAudioSource.StartFailure.self) {
      try await failing.start(mode: .meeting)
    }

    let relaunchedTransport = InMemoryTransport()
    let relaunched = Recorder(
      source: ScriptedAudioSource(), transport: relaunchedTransport, store: store, clock: clock)
    try await relaunched.recoverStoredRecordings()

    #expect(relaunchedTransport.sent.isEmpty)
    #expect(transport.sent.isEmpty)
    let leftovers =
      try FileManager.default.contentsOfDirectory(
        atPath: store.directory.path(percentEncoded: false))
    #expect(leftovers.isEmpty)
  }

  @Test func marksAreCarriedInTheMetadataOfTheChunkTheyFallIn() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 10)
    #expect(await recorder.mark() == 10_000)
    await source.emit(seconds: 15)
    #expect(await recorder.mark() == 25_000)
    await source.emit(seconds: 10)
    #expect(await recorder.mark() == 35_000)
    await source.emit(seconds: 5)
    _ = await stopAndLetUndoExpire()

    #expect(transport.sent.map(\.metadata.marks) == [[10_000, 25_000], [35_000]])
  }
}
