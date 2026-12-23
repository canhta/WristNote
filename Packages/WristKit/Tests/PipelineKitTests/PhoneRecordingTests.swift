import CaptureKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// A Recording made on the iPhone: the Recorder cuts the microphone's audio
/// into Chunks on disk and hands each to the iPhone's own pipeline, the way
/// Watch Chunks arrive (#109).
@Suite struct PhoneRecordingTests {
  let container: ModelContainer
  let directory: URL
  let store: ChunkStore
  let pipeline: NotePipeline

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
    store = ChunkStore(directory: directory.appending(path: "recordings"))
    pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft()) },
      destinations: []
    )
  }

  func recorder(_ source: ScriptedAudioSource, startSound: (any StartSound)? = nil) -> Recorder {
    let store = store
    let pipeline = pipeline
    return Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { try await pipeline.receive($0, kept: $1) },
        acknowledge: { try store.acknowledge($0) }),
      store: store, startSound: startSound, undoWindow: .milliseconds(10))
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  /// What the Recorder still keeps on disk for a Recording.
  func keptFiles(_ noteID: UUID) -> [String] {
    let folder = store.directory.appending(path: noteID.uuidString)
    return (try? FileManager.default.contentsOfDirectory(atPath: folder.path())) ?? []
  }

  @Test @MainActor func anIPhoneRecordingBecomesAReadyNoteThroughThePipeline() async throws {
    let source = ScriptedAudioSource()
    let recorder = recorder(source)

    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 31)
    _ = await recorder.mark()
    await source.emit(seconds: 4)
    await recorder.stop()

    try await waitUntil { (try? storedNote(noteID))?.status == .ready }
    let note = try #require(try storedNote(noteID))
    #expect(note.source == .iPhone)
    #expect(note.mode == .meeting)
    #expect(note.isPartial == false)
    #expect(note.recording?.chunkSequences == [0, 1])
    #expect(note.recording?.markMilliseconds == [31_000])
    #expect((34_900...35_100).contains(note.recording?.durationMilliseconds ?? 0))
    // The pipeline has every Chunk, so the Recorder lets them go.
    try await waitUntil { keptFiles(noteID).isEmpty }
  }

  @Test @MainActor func aPauseStaysInOneRecording() async throws {
    let source = ScriptedAudioSource()
    let recorder = recorder(source)

    let noteID = try await recorder.start()
    await source.emit(seconds: 2)
    await recorder.pause()
    try #expect(await recorder.resume())
    await source.emit(seconds: 3)
    await recorder.stop()

    try await waitUntil { (try? storedNote(noteID))?.status == .ready }
    let note = try #require(try storedNote(noteID))
    #expect(note.recording?.chunkSequences == [0, 1])
    #expect((4_900...5_100).contains(note.recording?.durationMilliseconds ?? 0))
  }

  @Test @MainActor func aCallEndsTheRecordingPartialWhenItIsNotResumed() async throws {
    let source = ScriptedAudioSource()
    let store = store
    let pipeline = pipeline
    let recorder = Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { try await pipeline.receive($0, kept: $1) },
        acknowledge: { try store.acknowledge($0) }),
      store: store, interruptionTimeout: .milliseconds(20))

    let noteID = try await recorder.start()
    await source.emit(seconds: 2)
    await recorder.interrupt()

    try await waitUntil { (try? storedNote(noteID))?.status == .ready }
    #expect(try storedNote(noteID)?.isPartial == true)
  }

  @Test @MainActor func aMeetingPlaysTheStartSoundFirst() async throws {
    let source = ScriptedAudioSource()
    let recorder = recorder(source, startSound: InstantStartSound())

    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 1)
    await recorder.stop()

    try await waitUntil { (try? storedNote(noteID))?.status == .ready }
    #expect(try storedNote(noteID)?.noticeGiven == true)
  }

  /// The pipeline has no room for the Chunks at first: they reach the Note
  /// without a relaunch.
  @Test @MainActor func aChunkThePipelineCannotTakeIsHandedOverAgain() async throws {
    let source = ScriptedAudioSource()
    let store = store
    let pipeline = pipeline
    let refusals = Mutex(2)
    let waits = Mutex<[Bool]>([])
    let recorder = Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { chunk, kept in
          let refuses = refusals.withLock { left in
            defer { left = max(0, left - 1) }
            return left > 0
          }
          if refuses { throw CocoaError(.fileWriteOutOfSpace) }
          try await pipeline.receive(chunk, kept: kept)
        }, retryDelay: .milliseconds(10),
        waiting: { _, isWaiting in waits.withLock { $0.append(isWaiting) } },
        acknowledge: { try store.acknowledge($0) }),
      store: store, undoWindow: .milliseconds(10))

    let noteID = try await recorder.start()
    await source.emit(seconds: 35)
    await recorder.stop()

    try await waitUntil { (try? storedNote(noteID))?.status == .ready }
    #expect(try storedNote(noteID)?.recording?.chunkSequences == [0, 1])
    try await waitUntil { keptFiles(noteID).isEmpty }
    #expect(waits.withLock { $0.first } == true)
    #expect(waits.withLock { $0.last } == false)
  }

  /// While the Engine works on one Recording's Note, a Recording that had to
  /// wait for room is said to be safe as soon as it is stored, and the next
  /// one is in the list.
  @Test @MainActor func recordingsAreSafeAndListedWhileANoteIsBeingMade() async throws {
    let gate = Gate()
    let engine = ScriptedEngine(draft: Fixture.draft())
    await engine.hold(at: gate)
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine }, destinations: [])
    let store = store
    let refusals = Mutex(1)
    let waits = Mutex<[Bool]>([])
    let source = ScriptedAudioSource()
    let recorder = Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { chunk, kept in
          let refuses = refusals.withLock { left in
            defer { left = max(0, left - 1) }
            return left > 0
          }
          if refuses { throw CocoaError(.fileWriteOutOfSpace) }
          try await pipeline.receive(chunk, kept: kept)
        }, retryDelay: .milliseconds(10),
        waiting: { _, isWaiting in waits.withLock { $0.append(isWaiting) } },
        acknowledge: { try store.acknowledge($0) }),
      store: store, undoWindow: .milliseconds(10))

    _ = try await recorder.start()
    await source.emit(seconds: 2)
    await recorder.finish()
    await gate.reached()
    #expect(waits.withLock { $0 } == [true, false])

    let next = try await recorder.start()
    await source.emit(seconds: 2)
    await recorder.finish()
    try await waitUntil { (try? storedNote(next)) != nil }

    await gate.release()
    try await waitUntil { (try? storedNote(next))?.status == .ready }
  }

  /// The Wearer deletes a Note that waits for room, and storage is still
  /// full: its Chunks are let go all the same, and nothing waits again.
  @Test @MainActor func aDeletedNotesChunksNeedNoRoom() async throws {
    let store = store
    let pipeline = pipeline
    let waits = Mutex<[Bool]>([])
    let chunks = directory.appending(path: "chunks")
    // A file where the folder belongs refuses every Chunk.
    try Data().write(to: chunks)
    let source = ScriptedAudioSource()
    let recorder = Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { try await pipeline.receive($0, kept: $1) }, retryDelay: .milliseconds(10),
        waiting: { _, isWaiting in waits.withLock { $0.append(isWaiting) } },
        acknowledge: { try store.acknowledge($0) }),
      store: store, undoWindow: .milliseconds(10))
    let noteID = try await recorder.start()
    await source.emit(seconds: 65)
    await recorder.finish()
    try await waitUntil { waits.withLock { $0 } == [true] }

    try await pipeline.delete(noteID: noteID)

    try await waitUntil { keptFiles(noteID).isEmpty }
    try await waitUntil { waits.withLock { $0.last } == false }
    #expect(waits.withLock { $0 } == [true, false])
    #expect(try storedNote(noteID) == nil)
  }

  /// A Chunk the pipeline has but the store cannot let go yet is not said to
  /// wait for room.
  @Test @MainActor func aChunkThatCannotBeLetGoDoesNotWaitForRoom() async throws {
    let store = store
    let pipeline = pipeline
    let failures = Mutex(1)
    let waits = Mutex<[Bool]>([])
    let source = ScriptedAudioSource()
    let recorder = Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { chunk, _ in try await pipeline.receive(chunk) },
        retryDelay: .milliseconds(10),
        waiting: { _, isWaiting in waits.withLock { $0.append(isWaiting) } },
        acknowledge: { key in
          let fails = failures.withLock { left in
            defer { left = max(0, left - 1) }
            return left > 0
          }
          if fails { throw CocoaError(.fileNoSuchFile) }
          try store.acknowledge(key)
        }),
      store: store, undoWindow: .milliseconds(10))
    let noteID = try await recorder.start()
    await source.emit(seconds: 2)
    await recorder.finish()

    try await waitUntil { (try? storedNote(noteID)) != nil && keptFiles(noteID).isEmpty }
    #expect(waits.withLock { $0 }.isEmpty)
  }

  /// The app was killed mid-Recording: at the next launch, what reached disk
  /// becomes a partial Note, the open Chunk's audio included.
  @Test @MainActor func aKilledRecordingIsKeptAsAPartialNote() async throws {
    let source = ScriptedAudioSource()
    let store = store
    // The pipeline never answers before the kill.
    let killed = Recorder(
      source: source, recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: { _, _ in throw CancellationError() }, acknowledge: { try store.acknowledge($0) }),
      store: store)
    let noteID = try await killed.start()
    await source.emit(seconds: 40)

    try await recorder(ScriptedAudioSource()).recoverStoredRecordings()

    try await waitUntil { (try? storedNote(noteID))?.status == .ready }
    let note = try #require(try storedNote(noteID))
    #expect(note.isPartial)
    #expect(note.source == .iPhone)
    #expect(note.recording?.chunkSequences == [0, 1])
    #expect((39_900...40_100).contains(note.recording?.durationMilliseconds ?? 0))
  }
}

/// The iPhone speaker, playing the start sound at once.
private struct InstantStartSound: StartSound {
  func play() async throws {}
}

/// Waits for the pipeline, which takes Chunks on its own task, to get there.
@MainActor func waitUntil(
  timeout: Duration = .seconds(20), sourceLocation: SourceLocation = #_sourceLocation,
  _ condition: () -> Bool
) async throws {
  let deadline = ContinuousClock.now + timeout
  while !condition() {
    guard ContinuousClock.now < deadline else {
      Issue.record("The condition did not hold within \(timeout)", sourceLocation: sourceLocation)
      return
    }
    try await Task.sleep(for: .milliseconds(10))
  }
}
