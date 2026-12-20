import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// What the iPhone's Notes list and Note screen ask of a Note (#120), through
/// `NoteCommands`, the seam the screens use: the stored Note and what the
/// Watch is told.
@Suite struct NoteCommandsTests {
  let container: ModelContainer
  let directory: URL
  let watch = FakeWatch()
  let pipeline: NotePipeline
  let commands: NoteCommands

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
    pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft()) },
      destinations: [],
      watch: watch
    )
    commands = NoteCommands(
      pipeline: pipeline,
      scheduler: PipelineScheduler(
        pipeline: pipeline, network: FakeNetworkPath(), backgroundRuns: FakeBackgroundRuns()))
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

  @Test @MainActor func renamingStoresTheTrimmedTitleAndTheWatchShowsIt() async throws {
    let noteID = try await readyNote()

    await commands.rename(noteID: noteID, to: "  Deck for Lan \n")

    #expect(try storedNote(noteID)?.title == "Deck for Lan")
    #expect(watch.reports.last?.title == "Deck for Lan")
  }

  @Test @MainActor func aBlankTitleKeepsTheOldOne() async throws {
    let noteID = try await readyNote()
    let title = try #require(try storedNote(noteID)?.title)
    let reports = watch.reports.count

    await commands.rename(noteID: noteID, to: "   ")

    #expect(try storedNote(noteID)?.title == title)
    #expect(watch.reports.count == reports)
  }

  @Test @MainActor func deletingRemovesTheNoteAndItsRecordingAndTellsTheWatch() async throws {
    let noteID = try await readyNote()
    let audio = try #require(try storedNote(noteID)?.recording?.audioFileName)

    await commands.delete(noteID: noteID)

    #expect(try storedNote(noteID) == nil)
    #expect(try ModelContext(container).fetchCount(FetchDescriptor<Recording>()) == 0)
    #expect(
      !FileManager.default.fileExists(
        atPath: directory.appending(path: "audio").appending(path: audio).path(
          percentEncoded: false)))
    #expect(watch.deleted == [noteID])
  }
}
