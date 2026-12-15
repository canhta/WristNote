import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Testing
import TransferKit
import WristKitTestSupport

@Suite(.timeLimit(.minutes(1)))
struct ResilienceTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let alerts = RecordedAlerts()
  let clock = TestClock()
  let store: ChunkStore
  let recorder: Recorder

  init() {
    store = ChunkStore(
      directory: FileManager.default.temporaryDirectory
        .appending(path: "ResilienceTests-\(UUID().uuidString)")
    )
    recorder = Recorder(
      source: source, transport: transport, store: store, alerts: alerts, clock: clock)
  }

  func stopAndLetUndoExpire() async -> Chunk {
    await recorder.stop()
    clock.advance(by: .seconds(3))
    return await transport.finalChunk()
  }

  @Test func pausingAndResumingStaysInOneRecordingAndSkipsThePausedAudio() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 10)
    await recorder.pause()
    #expect(await recorder.phase == .paused(noteID: noteID))
    await source.emit(seconds: 5)
    #expect(await recorder.mark() == nil)
    #expect(try await recorder.resume())
    #expect(await recorder.phase == .recording(noteID: noteID))
    await source.emit(seconds: 10)
    #expect(await recorder.mark() == 20_000)
    _ = await stopAndLetUndoExpire()

    let chunks = transport.sent
    #expect(
      chunks.allSatisfy {
        $0.metadata.recording.noteID == noteID && $0.metadata.recording.mode == .meeting
      })
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(chunks.map(\.metadata.startMilliseconds) == [0, 10_000])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [10_000, 10_000])
    #expect(chunks.map(\.metadata.isFinal) == [false, true])
    #expect(chunks.map(\.metadata.marks) == [[], [20_000]])
    #expect(chunks.map(\.metadata.isPartial) == [false, false])
  }

  @Test func stoppingWhilePausedFinishesTheRecordingAtOnce() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 10)
    await recorder.pause()
    await recorder.stop()
    let final = await transport.finalChunk()

    #expect(await recorder.phase == .idle)
    #expect(await source.isRunning == false)
    #expect(transport.sent.map(\.metadata.sequence) == [0, 1])
    #expect(final.metadata.startMilliseconds == 10_000)
    #expect(final.metadata.durationMilliseconds == 0)
    #expect(final.metadata.isPartial == false)
  }

  @Test func anInterruptionClosesTheChunkAndAlertsTheWearer() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 20)
    await recorder.interrupt()

    #expect(await recorder.phase == .interrupted(noteID: noteID))
    #expect(await source.isRunning == false)
    #expect(alerts.raised == [.interrupted(noteID: noteID)])
    #expect(transport.sent.map(\.metadata.durationMilliseconds) == [20_000])
    #expect(transport.sent.map(\.metadata.isFinal) == [false])
  }

  @Test func resumingAfterAnInterruptionContinuesTheSameRecording() async throws {
    let noteID = try await recorder.start(mode: .lecture)
    await source.emit(seconds: 20)
    await recorder.interrupt()
    clock.advance(by: .seconds(60))
    #expect(try await recorder.resume())
    await source.emit(seconds: 45)
    _ = await stopAndLetUndoExpire()

    #expect(alerts.raised == [.interrupted(noteID: noteID), .resumed(noteID: noteID)])
    let chunks = transport.sent
    #expect(
      chunks.allSatisfy {
        $0.metadata.recording.noteID == noteID && $0.metadata.recording.mode == .lecture
      })
    #expect(chunks.map(\.metadata.sequence) == [0, 1, 2])
    #expect(chunks.map(\.metadata.startMilliseconds) == [0, 20_000, 50_000])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [20_000, 30_000, 15_000])
    #expect(chunks.map(\.metadata.isFinal) == [false, false, true])
    #expect(chunks.map(\.metadata.isPartial) == [false, false, false])
  }

  @Test func aMicrophoneThatCannotRestartLeavesTheRecordingInterrupted() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 10)
    await recorder.interrupt()
    await source.failNextStart()

    await #expect(throws: ScriptedAudioSource.StartFailure.self) {
      try await recorder.resume()
    }
    #expect(await recorder.phase == .interrupted(noteID: noteID))
    #expect(try await recorder.resume())
  }

  @Test func anInterruptionNotResumedInFifteenMinutesEndsAsAPartialRecording() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 20)
    await recorder.interrupt()
    clock.advance(by: .seconds(15 * 60 - 1))
    #expect(await recorder.phase == .interrupted(noteID: noteID))
    #expect(transport.sent.map(\.metadata.isFinal) == [false])

    clock.advance(by: .seconds(1))
    let final = await transport.finalChunk()

    #expect(final.metadata.recording.noteID == noteID)
    #expect(final.metadata.sequence == 1)
    #expect(final.metadata.startMilliseconds == 20_000)
    #expect(final.metadata.durationMilliseconds == 0)
    #expect(final.metadata.isPartial)
    #expect(await recorder.phase == .idle)
    #expect(alerts.raised == [.interrupted(noteID: noteID), .endedPartial(noteID: noteID)])
  }

  /// The alert belongs to the step that seals the final Chunk: once the
  /// Chunk is out, the Wearer has been told, even while the microphone is
  /// still winding down, so nothing else can be alerted in between.
  @Test func aPartialRecordingIsAlertedTheMomentItsFinalChunkIsSent() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 5)
    await recorder.interrupt()
    await source.holdNextStop()

    clock.advance(by: .seconds(15 * 60))
    _ = await transport.finalChunk()

    #expect(alerts.raised.last == .endedPartial(noteID: noteID))
    await source.releaseStop()
  }

  /// Resuming while the microphone is still winding down from an
  /// interruption alerts in order: interrupted, then resumed.
  @Test func resumingDuringTheInterruptionsStopAlertsInOrder() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 5)
    await source.holdNextStop()

    async let interrupting: Void = recorder.interrupt()
    while await recorder.phase != .interrupted(noteID: noteID) { await Task.yield() }
    #expect(try await recorder.resume())
    await source.releaseStop()
    await interrupting

    #expect(alerts.raised == [.interrupted(noteID: noteID), .resumed(noteID: noteID)])
  }

  @Test func resumingCancelsThePartialTimeout() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 5)
    await recorder.interrupt()
    clock.advance(by: .seconds(10 * 60))
    #expect(try await recorder.resume())
    clock.advance(by: .seconds(20 * 60))
    await source.emit(seconds: 5)

    #expect(transport.sent.map(\.metadata.isFinal) == [false])
    if case .recording = await recorder.phase {} else { Issue.record("not recording") }
  }

  @Test func aCriticallyLowBatteryFinishesTheRecordingWithItsMarks() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 10)
    await recorder.mark()
    await source.emit(seconds: 2)
    await recorder.criticalBatteryReached()
    let final = await transport.finalChunk()

    #expect(final.metadata.durationMilliseconds == 12_000)
    #expect(final.metadata.marks == [10_000])
    #expect(final.metadata.isPartial == false)
    #expect(await recorder.phase == .idle)
    #expect(await source.isRunning == false)
    #expect(alerts.raised == [.endedOnLowBattery(noteID: noteID)])
  }

  @Test func aCriticallyLowBatteryFinishesAnInterruptedRecordingToo() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 10)
    await recorder.interrupt()
    await recorder.criticalBatteryReached()
    let final = await transport.finalChunk()

    #expect(final.metadata.sequence == 1)
    #expect(final.metadata.startMilliseconds == 10_000)
    #expect(final.metadata.isPartial == false)
    #expect(await recorder.phase == .idle)
    #expect(alerts.raised == [.interrupted(noteID: noteID), .endedOnLowBattery(noteID: noteID)])
  }

  func relaunch(now: @escaping @Sendable () -> Date = { .now }) -> (Recorder, InMemoryTransport) {
    let relaunchedTransport = InMemoryTransport()
    let relaunched = Recorder(
      source: ScriptedAudioSource(), transport: relaunchedTransport, store: store, clock: clock,
      now: now)
    return (relaunched, relaunchedTransport)
  }

  func audioFrames(of chunk: Chunk) throws -> Int {
    Int(try AVAudioFile(forReading: chunk.file).length)
  }

  @Test func aRecordingKilledMidwayKeepsTheChunkBeingWrittenAsItsPartialFinalChunk() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 45)
    #expect(transport.sent.map(\.metadata.sequence) == [0])
    let startedAt = transport.sent[0].metadata.recording.startedAt

    let (relaunched, relaunchedTransport) = relaunch(now: { startedAt.addingTimeInterval(3_600) })
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.allSatisfy { $0.metadata.recording.startedAt == startedAt })
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(
      chunks.allSatisfy {
        $0.metadata.recording.noteID == noteID && $0.metadata.recording.mode == .meeting
      })
    #expect(chunks.map(\.metadata.isFinal) == [false, true])
    #expect(chunks[1].metadata.startMilliseconds == 30_000)
    #expect(chunks[1].metadata.durationMilliseconds == 15_000)
    #expect(chunks[1].metadata.isPartial)
    #expect(chunks[1].file.pathExtension == "m4a")
    #expect(abs(try audioFrames(of: chunks[1]) - 240_000) <= 2_048)
    #expect(await relaunched.phase == .idle)
  }

  @Test func aMarkInTheChunkBeingWrittenSurvivesTheAppBeingKilled() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 35)
    #expect(await recorder.mark() == 35_000)
    await source.emit(seconds: 5)

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    #expect(relaunchedTransport.sent.map(\.metadata.marks) == [[], [35_000]])
  }

  @Test func aRecordingKilledWhilePausedEndsWithAnEmptyPartialFinalChunk() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 10)
    await recorder.pause()

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(chunks[1].metadata.startMilliseconds == 10_000)
    #expect(chunks[1].metadata.durationMilliseconds == 0)
    #expect(chunks[1].metadata.isFinal && chunks[1].metadata.isPartial)
  }

  @Test func aRecordingKilledRightAfterResumingEndsWithAnEmptyPartialFinalChunk() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 30)
    await recorder.pause()
    #expect(try await recorder.resume())

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(chunks[1].metadata.startMilliseconds == 30_000)
    #expect(chunks[1].metadata.durationMilliseconds == 0)
    #expect(chunks[1].metadata.isFinal && chunks[1].metadata.isPartial)
  }

  @Test func aRecoveredRecordingLeavesNothingOnTheWatchOnceEveryChunkIsAcknowledged() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 40)

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()
    for chunk in relaunchedTransport.sent { try store.acknowledge(chunk.metadata.key) }

    let folder = store.directory.appending(path: noteID.uuidString)
    #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
  }

  @Test func afterRelaunchOnlyChunksWithoutAReceiptAreSentAgain() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 65)
    _ = await stopAndLetUndoExpire()
    try store.acknowledge(ChunkKey(noteID: noteID, sequence: 1))

    let relaunchedTransport = InMemoryTransport()
    let relaunched = Recorder(
      source: ScriptedAudioSource(), transport: relaunchedTransport, store: store, clock: clock)
    try await relaunched.recoverStoredRecordings()

    #expect(relaunchedTransport.sent.map(\.metadata.sequence) == [0, 2])
    #expect(relaunchedTransport.sent.map(\.metadata.isFinal) == [false, true])
    #expect(
      relaunchedTransport.sent.map(\.metadata)
        == transport.sent.map(\.metadata).filter { $0.sequence != 1 })
  }

  @Test func aFinishedRecordingLeavesNothingOnTheWatchOnceEveryChunkIsAcknowledged() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 35)
    _ = await stopAndLetUndoExpire()

    for chunk in transport.sent.reversed() { try store.acknowledge(chunk.metadata.key) }

    let folder = store.directory.appending(path: noteID.uuidString)
    #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    let relaunchedTransport = InMemoryTransport()
    let relaunched = Recorder(
      source: ScriptedAudioSource(), transport: relaunchedTransport, store: store, clock: clock)
    try await relaunched.recoverStoredRecordings()
    #expect(relaunchedTransport.sent.isEmpty)
  }
}
