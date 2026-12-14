import AVFoundation
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

@Suite struct PartialRecordingTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(_ engine: any Engine) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: []
    )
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
        noteID: old.noteID, sequence: old.sequence, startMilliseconds: old.startMilliseconds,
        durationMilliseconds: old.durationMilliseconds, isFinal: true, mode: old.mode,
        marks: old.marks, isPartial: true),
      file: chunk.file)
  }

  @Test @MainActor func aRecordingTheWatchFinalisedAsPartialMakesAPartialNote() async throws {
    var chunks = try Fixture.chunks(count: 3)
    chunks[2] = endingPartial(chunks[2])
    let noteID = chunks[0].metadata.noteID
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
    let noteID = chunks[0].metadata.noteID
    let empty = directory.appending(path: "empty.m4a")
    try Fixture.writeEmptyAudio(to: empty)
    chunks[2] = endingPartial(
      Chunk(
        metadata: ChunkMetadata(
          noteID: noteID, sequence: 2, startMilliseconds: 2 * Fixture.chunkMilliseconds,
          durationMilliseconds: 0, isFinal: true, mode: .auto),
        file: empty))
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == true)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 2 * Fixture.chunkMilliseconds) < 100)
  }
}
