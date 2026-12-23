import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// A memo Recording from Chunks to a stored Note through the OpenAI Engine,
/// with the OpenAI service replaced by documented reply shapes.
@Suite struct MemoEndToEndTests {
  static let key = "sk-test-not-a-real-key"

  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(
    setup: OpenAISetup,
    destinations: [any Destination] = [],
    watch: FakeWatch? = nil
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: orNeedsKey { try? setup.engine().map { StagedEngine($0) } },
      destinations: destinations,
      watch: watch
    )
  }

  func acceptedSetup(_ transport: StubTransport) throws -> OpenAISetup {
    let setup = OpenAISetup(keyStore: InMemoryKeyStore(), transport: transport)
    try setup.accept(OpenAIDisclosure.current(), key: Self.key)
    return setup
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  static var replies: [StubTransport.Reply] {
    [
      OpenAIReply.transcription(
        "I'll send Lan the revised deck by Friday. Minh asked for the budget numbers."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ]
  }

  @Test @MainActor func memoChunksBecomeAReadyNoteWithTheEngineItems() async throws {
    let chunks = try Fixture.chunks(count: 2, mode: .memo)
    let noteID = chunks[0].metadata.recording.noteID
    let transport = StubTransport(Self.replies)
    let pipeline = pipeline(setup: try acceptedSetup(transport))

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.mode == .memo)
    #expect(note.title == "Deck for Lan")
    #expect(note.oneLiner == "Send Lan the revised deck by Friday; Minh wants the budget.")
    #expect(note.orderedItems.map(\.kind) == [.commitment, .ask])
    #expect(
      note.orderedItems.map(\.text) == [
        "Send Lan the revised deck by Friday.", "Minh asked for the budget numbers.",
      ])
    #expect(
      note.orderedItems.map(\.wristText) == [
        "Send Lan the revised deck", "Budget numbers for Minh",
      ])
    #expect(note.orderedItems.map(\.owner) == [.me, .named("Minh")])
    #expect(
      note.segments.map(\.text) == [
        "I'll send Lan the revised deck by Friday. Minh asked for the budget numbers."
      ])
    #expect(await transport.requests.count == 2)
  }

  @Test @MainActor func nothingGoesToOpenAIBeforeTheDisclosureIsAccepted() async throws {
    let chunks = try Fixture.chunks(count: 2, mode: .memo)
    let noteID = chunks[0].metadata.recording.noteID
    let transport = StubTransport(Self.replies)
    let setup = OpenAISetup(keyStore: InMemoryKeyStore(), transport: transport)
    let pipeline = pipeline(setup: setup)

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .queued)
    #expect(note.recording != nil)
    #expect(await transport.requests.isEmpty)
  }

  @Test @MainActor func aKeyWithoutTheCurrentDisclosureAcceptedDoesNotProcess() async throws {
    let chunks = try Fixture.chunks(count: 1, mode: .memo)
    let keyStore = InMemoryKeyStore()
    try keyStore.set(Self.key, for: "openai.key")
    try keyStore.set("0", for: "openai.disclosure")
    let transport = StubTransport(Self.replies)
    let pipeline = pipeline(setup: OpenAISetup(keyStore: keyStore, transport: transport))

    try await pipeline.receive(chunks[0])

    #expect(try storedNote(chunks[0].metadata.recording.noteID)?.status == .queued)
    #expect(await transport.requests.isEmpty)
  }

  @Test @MainActor func queuedNotesAreProcessedOnceTheDisclosureIsAccepted() async throws {
    let chunks = try Fixture.chunks(count: 2, mode: .memo)
    let noteID = chunks[0].metadata.recording.noteID
    let transport = StubTransport(Self.replies)
    let setup = OpenAISetup(keyStore: InMemoryKeyStore(), transport: transport)
    let pipeline = pipeline(setup: setup)
    for chunk in chunks { try await pipeline.receive(chunk) }

    try setup.accept(OpenAIDisclosure.current(), key: "  \(Self.key)\n")
    try await pipeline.processQueuedNotes()

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.orderedItems.map(\.kind) == [.commitment, .ask])
    let authorization = await transport.requests.map {
      $0.value(forHTTPHeaderField: "Authorization")
    }
    #expect(authorization == ["Bearer \(Self.key)", "Bearer \(Self.key)"])
  }

  @Test func anEmptyKeyIsNotAccepted() throws {
    let keyStore = InMemoryKeyStore()
    let setup = OpenAISetup(keyStore: keyStore, transport: StubTransport([]))

    #expect(throws: OpenAISetup.SetupError.emptyKey) {
      try setup.accept(OpenAIDisclosure.current(), key: " \n")
    }
    #expect(try setup.isReady() == false)
    #expect(keyStore.allValues.isEmpty)
  }

  @Test @MainActor func theReadyNoteReachesTheWatchWithoutTheKey() async throws {
    let chunks = try Fixture.chunks(count: 1, mode: .memo)
    let noteID = chunks[0].metadata.recording.noteID
    let keyStore = InMemoryKeyStore()
    let setup = OpenAISetup(keyStore: keyStore, transport: StubTransport(Self.replies))
    try setup.accept(OpenAIDisclosure.current(), key: Self.key)
    let watch = FakeWatch()
    let pipeline = pipeline(setup: setup, watch: watch)

    try await pipeline.receive(chunks[0])

    let note = try #require(try storedNote(noteID))
    let delivery = try #require(watch.notes.first)
    #expect(delivery.noteID == noteID)
    #expect(note.deliveries.isEmpty, "the Watch is not a Destination: no delivery record")
    #expect(delivery.recordedAt == note.recordedAt)
    #expect(delivery.title == "Deck for Lan")
    #expect(
      delivery.items.map(\.wristText) == ["Send Lan the revised deck", "Budget numbers for Minh"])
    #expect(!String(describing: delivery).contains(Self.key))
    let stored =
      [note.title, note.oneLiner] + note.segments.map(\.text) + note.orderedItems.map(\.text)
    #expect(!stored.contains { $0.contains(Self.key) })
    #expect(keyStore.allValues.filter { $0 == Self.key }.count == 1)
  }

  @Test @MainActor func aNoteDeletedFromTheWatchIsGoneWithItsAudioAndChunks() async throws {
    let chunks = try Fixture.chunks(count: 2, mode: .memo)
    let noteID = chunks[0].metadata.recording.noteID
    let pipeline = pipeline(setup: try acceptedSetup(StubTransport(Self.replies)))
    for chunk in chunks { try await pipeline.receive(chunk) }
    let audio = try #require(try storedNote(noteID)?.recording?.audioFileName)

    try await pipeline.delete(noteID: noteID)
    try await pipeline.resumeStoredRecordings()

    #expect(try storedNote(noteID) == nil)
    let files = [
      directory.appending(path: "audio").appending(path: audio),
      directory.appending(path: "chunks").appending(path: noteID.uuidString),
    ]
    #expect(
      !files.contains { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) })
  }
}
