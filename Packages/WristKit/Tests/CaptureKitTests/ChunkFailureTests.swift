import CaptureKit
import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// A Chunk the Watch cannot encode or record in its journal keeps its audio
/// as PCM and its sequence, and is sent once it can be: later in the same
/// Recording, or after a relaunch. A Recording never leaves the Watch while
/// such audio is still in its folder.
@Suite(.timeLimit(.minutes(1)))
struct ChunkFailureTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let alerts = RecordedAlerts()
  let clock = TestClock()
  let store: ChunkStore
  let recorder: Recorder

  init() {
    store = ChunkStore(
      directory: TestScratch.path("ChunkFailureTests")
    )
    recorder = Recorder(
      source: source, transport: transport, store: store, alerts: alerts, clock: clock)
  }

  func file(_ name: String, of noteID: UUID) -> URL {
    store.directory.appending(path: noteID.uuidString).appending(path: name)
  }

  func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  func relaunch() -> (Recorder, InMemoryTransport) {
    let relaunchedTransport = InMemoryTransport()
    let relaunched = Recorder(
      source: ScriptedAudioSource(), transport: relaunchedTransport, store: store, clock: clock)
    return (relaunched, relaunchedTransport)
  }

  func stopAndLetUndoExpire() async -> Chunk {
    await recorder.stop()
    clock.advance(by: .seconds(3))
    return await transport.finalChunk()
  }

  // MARK: Item 1: the PCM goes only once the Chunk is in the journal

  @Test func aChunkThatCannotBeRecordedInTheJournalKeepsItsAudioAndIsSentWhenItCanBe()
    async throws
  {
    let noteID = try await recorder.start()
    await source.emit(seconds: 30)
    let blocked = try BlockedPath(file("0.json", of: noteID))
    await source.emit(seconds: 10)

    #expect(transport.sent.isEmpty)
    #expect(exists(file("0.caf", of: noteID)))

    try blocked.clear()
    await source.emit(seconds: 25)
    let final = await stopAndLetUndoExpire()

    #expect(transport.sent.map(\.metadata.sequence) == [0, 1, 2])
    #expect(transport.sent.map(\.metadata.startMilliseconds) == [0, 30_000, 60_000])
    #expect(transport.sent.map(\.metadata.durationMilliseconds) == [30_000, 30_000, 5_000])
    #expect(final.metadata.sequence == 2)
    #expect(!exists(file("0.caf", of: noteID)))
  }

  @Test func aChunkThatCannotBeRecordedIsSentAfterARelaunch() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 30)
    let blocked = try BlockedPath(file("0.json", of: noteID))
    await source.emit(seconds: 10)
    try blocked.clear()

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(chunks.map(\.metadata.startMilliseconds) == [0, 30_000])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [30_000, 10_000])
    #expect(chunks.map(\.metadata.isFinal) == [false, true])
    #expect(!exists(file("0.caf", of: noteID)))
  }

  // MARK: Item 2: a Chunk that cannot be encoded keeps its sequence

  @Test func aChunkThatCannotBeEncodedAtRotationIsSentLaterWithItsSequence() async throws {
    let noteID = try await recorder.start()
    let blocked = try BlockedPath(file("0.m4a", of: noteID))
    await source.emit(seconds: 30)
    #expect(await recorder.mark() == 30_000)
    await source.emit(seconds: 10)

    #expect(transport.sent.isEmpty)
    #expect(exists(file("0.caf", of: noteID)))

    try blocked.clear()
    let final = await stopAndLetUndoExpire()

    #expect(transport.sent.map(\.metadata.sequence) == [0, 1])
    #expect(transport.sent.map(\.metadata.startMilliseconds) == [0, 30_000])
    #expect(transport.sent.map(\.metadata.durationMilliseconds) == [30_000, 10_000])
    #expect(transport.sent.map(\.metadata.marks) == [[30_000], []])
    #expect(final.metadata.sequence == 1)
    #expect(!exists(file("0.caf", of: noteID)))
  }

  @Test func aChunkThatCannotBeEncodedAtRotationIsSentAfterARelaunch() async throws {
    let noteID = try await recorder.start()
    let blocked = try BlockedPath(file("0.m4a", of: noteID))
    await source.emit(seconds: 40)
    try blocked.clear()

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.map(\.metadata.sequence) == [0, 1])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [30_000, 10_000])
    #expect(chunks.map(\.metadata.isFinal) == [false, true])
    #expect(chunks[1].metadata.isPartial)
  }

  @Test func aFinalChunkThatCannotBeEncodedKeepsTheRecordingOnTheWatchUntilItIsSent()
    async throws
  {
    let noteID = try await recorder.start()
    await source.emit(seconds: 35)
    #expect(await recorder.mark() == 35_000)
    let blocked = try BlockedPath(file("1.m4a", of: noteID))
    await recorder.stop()
    clock.advance(by: .seconds(3))
    while await recorder.phase != .idle { await Task.yield() }

    #expect(transport.sent.map(\.metadata.sequence) == [0])
    try store.acknowledge(ChunkKey(noteID: noteID, sequence: 0))
    #expect(exists(file("1.caf", of: noteID)))

    try blocked.clear()
    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.map(\.metadata.sequence) == [1])
    #expect(chunks.map(\.metadata.isFinal) == [true])
    #expect(chunks.map(\.metadata.isPartial) == [false])
    #expect(chunks.map(\.metadata.marks) == [[35_000]])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [5_000])

    try store.acknowledge(ChunkKey(noteID: noteID, sequence: 1))
    #expect(!exists(store.directory.appending(path: noteID.uuidString)))
  }

  // MARK: Item 3: recovery that cannot encode keeps the audio and its Marks

  @Test func aRecoveryThatCannotEncodeTheOpenChunkKeepsItAndItsMarksForTheNextLaunch()
    async throws
  {
    let noteID = try await recorder.start()
    await source.emit(seconds: 35)
    #expect(await recorder.mark() == 35_000)
    await source.emit(seconds: 5)
    let blocked = try BlockedPath(file("1.m4a", of: noteID))

    let (first, firstTransport) = relaunch()
    try await first.recoverStoredRecordings()

    #expect(firstTransport.sent.map(\.metadata.sequence) == [0])
    try store.acknowledge(ChunkKey(noteID: noteID, sequence: 0))
    #expect(exists(file("1.caf", of: noteID)))

    try blocked.clear()
    let (second, secondTransport) = relaunch()
    try await second.recoverStoredRecordings()

    let chunks = secondTransport.sent
    #expect(chunks.map(\.metadata.sequence) == [1])
    #expect(chunks.map(\.metadata.isFinal) == [true])
    #expect(chunks.map(\.metadata.isPartial) == [true])
    #expect(chunks.map(\.metadata.marks) == [[35_000]])
    #expect(chunks.map(\.metadata.startMilliseconds) == [30_000])
    #expect(chunks.map(\.metadata.durationMilliseconds) == [10_000])

    try store.acknowledge(ChunkKey(noteID: noteID, sequence: 1))
    #expect(!exists(store.directory.appending(path: noteID.uuidString)))
  }

  @Test func anEmptyRecoveredFinalChunkKeepsTheMarksOfTheOpenChunk() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 35)
    #expect(await recorder.mark() == 35_000)
    try FileManager.default.removeItem(at: file("1.caf", of: noteID))

    let (relaunched, relaunchedTransport) = relaunch()
    try await relaunched.recoverStoredRecordings()

    let final = try #require(relaunchedTransport.sent.last)
    #expect(final.metadata.isFinal && final.metadata.isPartial)
    #expect(final.metadata.durationMilliseconds == 0)
    #expect(final.metadata.marks == [35_000])
  }

  // MARK: A Chunk that cannot be opened, as when storage is full

  @Test func aRecordingCarriesOnOnceItsNextChunkCanBeOpenedAndIsPartial() async throws {
    let noteID = try await recorder.start()
    let blocked = try BlockedPath(file("1.caf", of: noteID))
    await source.emit(seconds: 40)
    #expect(await recorder.mark() == nil)

    try blocked.clear()
    clock.advance(by: .seconds(2))
    await source.emit(seconds: 10)
    #expect(await recorder.mark() == 40_000)
    let final = await stopAndLetUndoExpire()

    #expect(transport.sent.map(\.metadata.sequence) == [0, 1])
    #expect(transport.sent.map(\.metadata.startMilliseconds) == [0, 30_000])
    #expect(transport.sent.map(\.metadata.durationMilliseconds) == [30_000, 10_000])
    #expect(final.metadata.marks == [40_000])
    #expect(final.metadata.isPartial)
    #expect(
      alerts.raised == [
        .notSaving(noteID: noteID), .savingAgain(noteID: noteID),
        .endedMissingAudio(noteID: noteID),
      ])
  }
}
