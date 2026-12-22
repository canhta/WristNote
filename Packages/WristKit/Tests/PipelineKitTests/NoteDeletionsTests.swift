import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// Deleting a Note on the iPhone, as Mail deletes: hidden at once, with an
/// Undo that brings it back whole, and deleted for good, here and on the
/// Watch, only once the Undo window closes or the app goes to the
/// background (`NoteDeletions`, the one path every delete takes).
@Suite struct NoteDeletionsTests {
  let container: ModelContainer
  let directory: URL
  let watch = FakeWatch()
  let commands: NoteCommands

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: {
        ScriptedEngine(draft: Fixture.draft(items: [Fixture.item(.task, "Book the room")]))
      },
      destinations: [],
      watch: watch
    )
    commands = NoteCommands(
      pipeline: pipeline,
      scheduler: PipelineScheduler(
        pipeline: pipeline, network: FakeNetworkPath(), backgroundRuns: FakeBackgroundRuns()))
  }

  /// An Undo window that never closes on its own.
  static let neverCloses: @Sendable () async throws -> Void = {
    try await Task.sleep(for: .seconds(3600))
  }

  func readyNote() async throws -> UUID {
    let chunks = try Fixture.chunks(count: 1)
    for chunk in chunks { try await commands.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try ModelContext(container).fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    ).first
  }

  func audioExists(_ fileName: String) -> Bool {
    FileManager.default.fileExists(
      atPath: directory.appending(path: "audio").appending(path: fileName).path(
        percentEncoded: false))
  }

  @Test @MainActor func aDeletedNoteHidesAtOnceButNothingIsDeletedYet() async throws {
    let noteID = try await readyNote()
    let audio = try #require(try storedNote(noteID)?.recording?.audioFileName)
    let deletions = NoteDeletions(commands: commands, wait: Self.neverCloses)

    deletions.delete([noteID])

    #expect(deletions.hidden == [noteID])
    #expect(deletions.offer?.noteIDs == [noteID])
    #expect(try storedNote(noteID) != nil)
    #expect(audioExists(audio))
    #expect(watch.deleted.isEmpty)
  }

  @Test @MainActor func undoBringsTheNoteBackWhole() async throws {
    let noteID = try await readyNote()
    let audio = try #require(try storedNote(noteID)?.recording?.audioFileName)
    let deletions = NoteDeletions(commands: commands, wait: Self.neverCloses)
    deletions.delete([noteID])

    deletions.undo()
    // Going to the background later deletes nothing.
    await deletions.commit()

    #expect(deletions.hidden.isEmpty)
    #expect(deletions.offer == nil)
    #expect(try storedNote(noteID)?.orderedItems.map(\.text) == ["Book the room"])
    #expect(audioExists(audio))
    #expect(watch.deleted.isEmpty)
  }

  @Test @MainActor func whenTheUndoWindowClosesTheNoteIsDeletedForGood() async throws {
    let noteID = try await readyNote()
    let audio = try #require(try storedNote(noteID)?.recording?.audioFileName)
    let deletions = NoteDeletions(commands: commands, wait: {})

    deletions.delete([noteID])
    for _ in 0..<200 where !watch.deleted.contains(noteID) {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(deletions.offer == nil)
    #expect(try storedNote(noteID) == nil)
    #expect(!audioExists(audio))
    #expect(watch.deleted == [noteID])
    // Still hidden, so it never shows while the screens catch up.
    #expect(deletions.hidden == [noteID])
    deletions.undo()
    #expect(try storedNote(noteID) == nil)
  }

  @Test @MainActor func goingToTheBackgroundDeletesForGoodWithoutWaiting() async throws {
    let first = try await readyNote()
    let second = try await readyNote()
    let deletions = NoteDeletions(commands: commands, wait: Self.neverCloses)
    deletions.delete([first])
    // A second deletion takes the Undo; the first is no longer offered.
    deletions.delete([second])
    #expect(deletions.offer?.noteIDs == [second])

    await deletions.commit()

    #expect(deletions.offer == nil)
    #expect(try storedNote(first) == nil)
    #expect(try storedNote(second) == nil)
    #expect(Set(watch.deleted) == [first, second])
  }
}
