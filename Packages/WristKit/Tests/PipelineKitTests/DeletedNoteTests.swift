import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import EngineKit
@testable import PipelineKit

/// A Note the Wearer deleted stays deleted, even when the Watch sends one of
/// its Chunks again (it does until it hears a receipt).
@Suite struct DeletedNoteTests {
  let directory: URL
  let store: URL

  init() throws {
    directory = try Fixture.directory()
    store = directory.appending(path: "store.sqlite")
  }

  /// A file-backed store, so a second container stands in for a relaunch.
  func container() throws -> ModelContainer {
    try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(url: store, cloudKitDatabase: .none))
  }

  func pipeline(
    _ container: ModelContainer, dataRemoved: Changeable<[UUID]> = Changeable([])
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft()) },
      destinations: [],
      noteDataRemoved: { dataRemoved.current.append($0) }
    )
  }

  @Test func deletingANoteTellsTheAppToRemoveWhatTheEngineKeptForIt() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    let dataRemoved = Changeable<[UUID]>([])
    let pipeline = pipeline(try container(), dataRemoved: dataRemoved)
    for chunk in chunks { try await pipeline.receive(chunk) }

    try await pipeline.delete(noteID: noteID)

    #expect(dataRemoved.current == [noteID])
  }

  func noteCount(_ container: ModelContainer) throws -> Int {
    try ModelContext(container).fetchCount(FetchDescriptor<Note>())
  }

  var inboxFolders: [String] {
    (try? FileManager.default.contentsOfDirectory(
      atPath: directory.appending(path: "chunks").path(percentEncoded: false))) ?? []
  }

  @Test func aChunkResentForADeletedNoteIsDroppedAndMakesNoNote() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    let container = try container()
    let pipeline = pipeline(container)
    for chunk in chunks { try await pipeline.receive(chunk) }
    try await pipeline.delete(noteID: noteID)

    // The Watch never got the receipt for the last Chunk and sends it again.
    try await pipeline.receive(chunks[1])

    #expect(try noteCount(container) == 0)
    #expect(inboxFolders.isEmpty)
  }

  @Test func aDeletedNoteStaysDeletedAcrossARelaunch() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    try await pipeline(try container()).delete(noteID: noteID)
    // Deleted on the Watch before any Chunk reached the iPhone.

    let relaunched = try container()
    let pipeline = pipeline(relaunched)
    // The transport stores a Chunk in the inbox before handing it on.
    try ChunkInbox(directory: directory.appending(path: "chunks")).store(chunks[0])
    try await pipeline.resumeStoredRecordings()
    try await pipeline.receive(chunks[1])

    #expect(try noteCount(relaunched) == 0)
    #expect(inboxFolders.isEmpty)
  }
}
