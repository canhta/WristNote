import AVFoundation
import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

@Suite struct PartialRecordingTests {
  let container: ModelContainer
  let directory: URL
  static let start = Date(timeIntervalSince1970: 1_800_000_000)
  let clock = Changeable(PartialRecordingTests.start)

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(_ engine: any Engine, destinations: [any Destination] = []) -> NotePipeline {
    let clock = clock
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: destinations,
      syncTimeout: SyncTimeout(afterFinal: 20 * 60, withoutFinal: 30 * 60),
      now: { clock.current }
    )
  }

  /// Sets the pipeline's clock to this many minutes after the start.
  func minutesLater(_ minutes: Double) {
    clock.current = Self.start.addingTimeInterval(minutes * 60)
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  /// The Chunk with its metadata changed, as the Watch sends it when a
  /// Recording is cut short.
  func endingPartial(_ chunk: Chunk) -> Chunk {
    let old = chunk.metadata
    return Chunk(
      metadata: ChunkMetadata(
        recording: old.recording, sequence: old.sequence, startMilliseconds: old.startMilliseconds,
        durationMilliseconds: old.durationMilliseconds, isFinal: true, marks: old.marks,
        isPartial: true),
      file: chunk.file)
  }

  @Test @MainActor func aRecordingTheWatchFinalisedAsPartialMakesAPartialNote() async throws {
    var chunks = try Fixture.chunks(count: 3)
    chunks[2] = endingPartial(chunks[2])
    let noteID = chunks[0].metadata.recording.noteID
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == true)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 3 * Fixture.chunkMilliseconds) < 100)
  }

  @Test @MainActor func anEmptyFinalChunkClosesARecordingCutShort() async throws {
    var chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    let empty = directory.appending(path: "empty.m4a")
    try Fixture.writeEmptyAudio(to: empty)
    chunks[2] = endingPartial(
      Chunk(
        metadata: ChunkMetadata(
          recording: RecordingStart(noteID: noteID, mode: .auto), sequence: 2,
          startMilliseconds: 2 * Fixture.chunkMilliseconds, durationMilliseconds: 0, isFinal: true),
        file: empty))
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == true)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 2 * Fixture.chunkMilliseconds) < 100)
  }

  // MARK: - Recordings that stop arriving

  @Test @MainActor func aGapAfterTheFinalChunkIsFinishedAsPartialOnceTheWaitIsOver() async throws {
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    let pipeline = pipeline(ScriptedEngine(draft: Fixture.draft()))
    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[2])

    minutesLater(19)
    try await pipeline.finishStalledRecordings()
    #expect(try storedNote(noteID)?.status == .syncing)

    minutesLater(21)
    try await pipeline.finishStalledRecordings()
    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == true)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 2 * Fixture.chunkMilliseconds) < 100)
  }

  /// Issue #32: the Watch app was suspended after an interruption and never
  /// sent its final Chunk.
  @Test @MainActor func aRecordingWithNoFinalChunkIsFinishedAsPartialAfterTheLongerWait()
    async throws
  {
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    let pipeline = pipeline(ScriptedEngine(draft: Fixture.draft()))
    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[1])

    minutesLater(29)
    try await pipeline.finishStalledRecordings()
    #expect(try storedNote(noteID)?.status == .syncing)

    minutesLater(31)
    try await pipeline.finishStalledRecordings()
    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == true)
  }

  @Test @MainActor func theWaitCountsFromTheNewestChunk() async throws {
    let chunks = try Fixture.chunks(count: 4)
    let noteID = chunks[0].metadata.recording.noteID
    let pipeline = pipeline(ScriptedEngine(draft: Fixture.draft()))
    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[1])
    minutesLater(25)
    try await pipeline.receive(chunks[2])

    minutesLater(35)
    try await pipeline.finishStalledRecordings()

    #expect(try storedNote(noteID)?.status == .syncing)
  }

  @Test @MainActor func aChunkArrivingFinishesOtherRecordingsThatStalled() async throws {
    let stalled = try Fixture.chunks(count: 2)
    let next = try Fixture.chunks(count: 1)
    let pipeline = pipeline(ScriptedEngine(draft: Fixture.draft()))
    try await pipeline.receive(stalled[0])

    minutesLater(31)
    try await pipeline.receive(next[0])

    #expect(try storedNote(stalled[0].metadata.recording.noteID)?.status == .ready)
    #expect(try storedNote(stalled[0].metadata.recording.noteID)?.isPartial == true)
  }

  @Test @MainActor func aRecordingThatStalledWhileTheAppWasClosedIsFinishedAtLaunch()
    async throws
  {
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    // The transport stored two Chunks just before the app was killed.
    let inbox = ChunkInbox(directory: directory.appending(path: "chunks"))
    try inbox.store(chunks[0])
    try inbox.store(chunks[2])
    try await pipeline(ScriptedEngine(draft: Fixture.draft())).resumeStoredRecordings()
    #expect(try storedNote(noteID)?.status == .syncing)

    // The next launch, as ChunkReception.start does it.
    minutesLater(21)
    let relaunched = pipeline(ScriptedEngine(draft: Fixture.draft()))
    try await relaunched.resumeStoredRecordings()
    try await relaunched.finishStalledRecordings()

    #expect(try storedNote(noteID)?.status == .ready)
    #expect(try storedNote(noteID)?.isPartial == true)
  }

  @Test @MainActor func aLateChunkRemakesANoteFinishedAsPartialWithoutDeliveringTwice()
    async throws
  {
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    let engine = ScriptedEngine(draft: Fixture.draft())
    let files = ScriptedDestination("files")
    let pipeline = pipeline(engine, destinations: [files])
    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[2])
    minutesLater(21)
    try await pipeline.finishStalledRecordings()
    #expect(try storedNote(noteID)?.isPartial == true)

    // The missing Chunk turns up after all: the Recording is not lost.
    try await pipeline.receive(chunks[1])

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == false)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 3 * Fixture.chunkMilliseconds) < 100)
    #expect(await engine.inputs.count == 2)
    #expect(files.deliveries.count == 1)
    #expect(
      note.deliveries == [DeliveryRecord(destination: DestinationID("files"), succeeded: true)])
  }

  @Test @MainActor func aDuplicateChunkDoesNotRemakeAWholeNote() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)
    for chunk in chunks { try await pipeline.receive(chunk) }

    try await pipeline.receive(chunks[1])

    #expect(try storedNote(noteID)?.status == .ready)
    #expect(await engine.inputs.count == 1)
  }
}
