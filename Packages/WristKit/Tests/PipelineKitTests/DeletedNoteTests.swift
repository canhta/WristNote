import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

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

  func pipeline(_ container: ModelContainer, keptReplies: KeptReplies? = nil) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft()) },
      destinations: [],
      keptReplies: keptReplies
    )
  }

  /// A reply kept from an Engine call for the Note, as after the app was
  /// quit mid-upload (#49).
  static func keepReply(in replies: KeptReplies, for noteID: UUID) throws {
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
    request.httpMethod = "POST"
    request.httpBody = Data(noteID.uuidString.utf8)
    try replies.keep(Data(#"{"text":"transcript"}"#.utf8), for: UploadKey(request), of: noteID)
  }

  static func hasReplies(in folder: URL, for noteID: UUID) -> Bool {
    FileManager.default.fileExists(
      atPath: folder.appending(path: noteID.uuidString).path(percentEncoded: false))
  }

  @Test func deletingANoteRemovesTheRepliesKeptForItAndNoOtherNotes() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    let other = UUID()
    let folder = directory.appending(path: "replies")
    let replies = try KeptReplies(directory: folder)
    let pipeline = pipeline(try container(), keptReplies: replies)
    for chunk in chunks { try await pipeline.receive(chunk) }
    try Self.keepReply(in: replies, for: noteID)
    try Self.keepReply(in: replies, for: other)

    try await pipeline.delete(noteID: noteID)

    #expect(!Self.hasReplies(in: folder, for: noteID))
    #expect(Self.hasReplies(in: folder, for: other))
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
