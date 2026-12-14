import AVFoundation
import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

@Suite struct NotePipelineTests {
  let container: ModelContainer
  let inbox: URL

  init() throws {
    container = try Fixture.container()
    inbox = try Fixture.directory()
  }

  func pipeline(
    _ engine: any Engine,
    destinations: [any Destination] = []
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: inbox.appending(path: "chunks")),
      audioDirectory: inbox.appending(path: "audio"),
      engine: { engine },
      destinations: destinations
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  @MainActor func noteCount() throws -> Int {
    try container.mainContext.fetchCount(FetchDescriptor<Note>())
  }

  @Test @MainActor func chunksInOrderBecomeAReadyNote() async throws {
    let chunks = try Fixture.chunks(count: 3)
    let engine = ScriptedEngine(draft: Fixture.draft(title: "Send the deck"))
    let pipeline = pipeline(engine)

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(note.status == .ready)
    #expect(note.title == "Send the deck")
    #expect(note.isPartial == false)
    let input = try #require(await engine.inputs.first)
    #expect(abs(input.durationMilliseconds - 3 * Fixture.chunkMilliseconds) < 100)
  }

  @Test @MainActor func chunksTheTransferAlreadyStoredAreProcessed() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let inbox = ChunkInbox(directory: inbox.appending(path: "chunks"))
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    for chunk in chunks {
      try inbox.store(chunk)
      try await pipeline.receive(
        Chunk(metadata: chunk.metadata, file: inbox.audioFile(for: chunk.metadata.key)))
    }

    #expect(try storedNote(chunks[0].metadata.noteID)?.status == .ready)
    #expect(await engine.inputs.count == 1)
  }

  @Test @MainActor func recordingsStoredBeforeARelaunchAreResumed() async throws {
    let complete = try Fixture.chunks(count: 2)
    let incomplete = try Fixture.chunks(count: 3)
    let inbox = ChunkInbox(directory: inbox.appending(path: "chunks"))
    for chunk in complete + incomplete.prefix(2) { try inbox.store(chunk) }
    let engine = ScriptedEngine(draft: Fixture.draft())

    try await pipeline(engine).resumeStoredRecordings()

    #expect(try storedNote(complete[0].metadata.noteID)?.status == .ready)
    #expect(try storedNote(incomplete[0].metadata.noteID)?.status == .syncing)
    #expect(await engine.inputs.count == 1)
  }

  @Test @MainActor func theReassembledRecordingPlays() async throws {
    let chunks = try Fixture.chunks(count: 3)
    let pipeline = pipeline(ScriptedEngine(draft: Fixture.draft()))

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    let fileName = try #require(note.recording?.audioFileName)
    let player = try AVAudioPlayer(
      contentsOf: inbox.appending(path: "audio").appending(path: fileName))
    #expect(player.prepareToPlay())
    #expect(abs(player.duration - 3 * Double(Fixture.chunkMilliseconds) / 1000) < 0.1)
  }

  @Test @MainActor func aNoteIsSyncingUntilItsFinalChunkArrives() async throws {
    let chunks = try Fixture.chunks(count: 3)
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[1])

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(note.status == .syncing)
    #expect(await engine.inputs.isEmpty)
  }

  @Test @MainActor func chunksOutOfOrderAreProcessedOnceAllHaveArrived() async throws {
    let chunks = try Fixture.chunks(count: 4)
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    for index in [3, 1, 0] { try await pipeline.receive(chunks[index]) }
    #expect(try storedNote(chunks[0].metadata.noteID)?.status == .syncing)
    try await pipeline.receive(chunks[2])

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == false)
    #expect(await engine.inputs.count == 1)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 4 * Fixture.chunkMilliseconds) < 100)
  }

  @Test @MainActor func duplicateChunksMakeOneNoteProcessedOnce() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    for chunk in [chunks[0], chunks[0], chunks[1], chunks[1], chunks[0]] {
      try await pipeline.receive(chunk)
    }

    #expect(try noteCount() == 1)
    #expect(await engine.inputs.count == 1)
    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(note.status == .ready)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 2 * Fixture.chunkMilliseconds) < 100)
  }

  @Test @MainActor func aChunkMissingBeforeTheFinalOneMakesAPartialNote() async throws {
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.noteID
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[2])
    #expect(try storedNote(noteID)?.status == .syncing)
    try await pipeline.finish(noteID: noteID)

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == true)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - 2 * Fixture.chunkMilliseconds) < 100)
  }

  @Test @MainActor func itemsCitingUnknownSegmentsAreDropped() async throws {
    let chunks = try Fixture.chunks(count: 1)
    let draft = Fixture.draft(
      items: [
        Fixture.item(.commitment, "Send Lan the deck", segments: [0]),
        Fixture.item(.ask, "Review the budget", segments: [7]),
        Fixture.item(.followUp, "Minh sends the numbers", segments: [1, 9]),
        Fixture.item(.keyPoint, "Launch moves to May", segments: []),
        Fixture.item(.decision, "Ship on Friday", segments: [1]),
      ],
      segments: [Fixture.segment(0), Fixture.segment(1)]
    )
    let pipeline = pipeline(ScriptedEngine(draft: draft))

    try await pipeline.receive(chunks[0])

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(note.orderedItems.map(\.text) == ["Send Lan the deck", "Ship on Friday"])
  }

  @Test @MainActor func wristTextIsTruncatedToEightWords() async throws {
    let chunks = try Fixture.chunks(count: 1)
    let draft = Fixture.draft(items: [
      Fixture.item(
        .commitment,
        "Send Lan the revised deck before the review",
        wristText: "Send  Lan the revised\ndeck before the Friday design review"
      ),
      Fixture.item(.ask, "Book the room", wristText: "Book the room"),
    ])
    let pipeline = pipeline(ScriptedEngine(draft: draft))

    try await pipeline.receive(chunks[0])

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(
      note.orderedItems.map(\.wristText) == [
        "Send Lan the revised deck before the Friday", "Book the room",
      ])
    #expect(note.orderedItems.first?.text == "Send Lan the revised deck before the review")
  }

  @Test @MainActor func anEngineFailureLeavesAFailedNoteWithItsRecording() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let destination = RecordingDestination()
    let pipeline = pipeline(ScriptedEngine(.failure), destinations: [destination])

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunks[0].metadata.noteID))
    #expect(note.status == .failed)
    #expect(note.recording != nil)
    #expect(await destination.deliveries.isEmpty)
  }

  @Test @MainActor func aReadyNoteIsDeliveredWithItsValidatedItems() async throws {
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.noteID
    let draft = Fixture.draft(
      title: "Deck review",
      items: [
        Fixture.item(.commitment, "Send Lan the deck", segments: [0]),
        Fixture.item(.ask, "Review the budget", segments: [4]),
      ]
    )
    let destination = RecordingDestination()
    let pipeline = pipeline(ScriptedEngine(draft: draft), destinations: [destination])

    try await pipeline.receive(chunks[0])

    let delivery = try #require(await destination.deliveries.first)
    #expect(await destination.deliveries.count == 1)
    #expect(delivery.noteID == noteID)
    #expect(delivery.title == "Deck review")
    #expect(delivery.items.map(\.text) == ["Send Lan the deck"])
    let note = try #require(try storedNote(noteID))
    #expect(
      note.deliveries == [DeliveryRecord(destination: DestinationID("recording"), succeeded: true)])
  }

  @Test @MainActor func unreadableChunkAudioFailsTheNoteAndKeepsTheChunks() async throws {
    let chunk = try #require(try Fixture.chunks(count: 1).first)
    try Data("not audio".utf8).write(to: chunk.file)
    let engine = ScriptedEngine(draft: Fixture.draft())
    let pipeline = pipeline(engine)

    await #expect(throws: (any Error).self) { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(chunk.metadata.noteID))
    #expect(note.status == .failed)
    #expect(await engine.inputs.isEmpty)
    let stored = inbox.appending(path: "chunks/\(chunk.metadata.noteID.uuidString)/0.m4a")
    #expect(FileManager.default.fileExists(atPath: stored.path(percentEncoded: false)))
  }
}
