import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// Deleting a Note or a to-do on the iPhone, as Mail deletes: hidden at once,
/// with an Undo (the bar's, or the window's shake) that brings it back whole,
/// and deleted for good, here and on the Watch, only once the Undo window
/// closes or the app goes to the background (`Deletions`, the one path every
/// delete takes).
@Suite struct DeletionsTests {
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
  static let neverCloses: @Sendable (Duration) async throws -> Void = { _ in
    try await Task.sleep(for: .seconds(3600))
  }
  /// An Undo window that closes at once.
  static let closesAtOnce: @Sendable (Duration) async throws -> Void = { _ in
    await Task.yield()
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
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)

    deletions.delete([.note(noteID)], undoManager: nil, actionName: "Delete")

    #expect(deletions.hidden == [.note(noteID)])
    #expect(deletions.offer?.deleted == [.note(noteID)])
    #expect(try storedNote(noteID) != nil)
    #expect(audioExists(audio))
    #expect(watch.deleted.isEmpty)
  }

  @Test @MainActor func undoBringsTheNoteBackWhole() async throws {
    let noteID = try await readyNote()
    let audio = try #require(try storedNote(noteID)?.recording?.audioFileName)
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    deletions.delete([.note(noteID)], undoManager: nil, actionName: "Delete")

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
    let deletions = Deletions(commands: commands, sleep: Self.closesAtOnce)

    deletions.delete([.note(noteID)], undoManager: nil, actionName: "Delete")
    for _ in 0..<200 where !watch.deleted.contains(noteID) {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(deletions.offer == nil)
    #expect(try storedNote(noteID) == nil)
    #expect(!audioExists(audio))
    #expect(watch.deleted == [noteID])
    // Still hidden, so it never shows while the screens catch up.
    #expect(deletions.hidden == [.note(noteID)])
    deletions.undo()
    #expect(try storedNote(noteID) == nil)
  }

  @Test @MainActor func goingToTheBackgroundDeletesForGoodWithoutWaiting() async throws {
    let first = try await readyNote()
    let second = try await readyNote()
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    deletions.delete([.note(first)], undoManager: nil, actionName: "Delete")
    // A second deletion takes the Undo; the first is no longer offered.
    deletions.delete([.note(second)], undoManager: nil, actionName: "Delete")
    #expect(deletions.offer?.deleted == [.note(second)])

    await deletions.commit()

    #expect(deletions.offer == nil)
    #expect(try storedNote(first) == nil)
    #expect(try storedNote(second) == nil)
    #expect(Set(watch.deleted) == [first, second])
  }

  /// The ready Note's one to-do, "Book the room", as the screens delete it.
  @MainActor func toDo(of noteID: UUID) throws -> Deletions.Deleted {
    let item = try #require(try storedNote(noteID)?.orderedItems.first)
    return .toDo(item.kind, position: item.position, noteID: noteID)
  }

  @Test @MainActor func aDeletedToDoHidesAtOnceAndUndoBringsItBack() async throws {
    let noteID = try await readyNote()
    let toDo = try toDo(of: noteID)
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    let item = try #require(try storedNote(noteID)?.orderedItems.first)

    deletions.delete([toDo], undoManager: nil, actionName: "Delete")

    #expect(deletions.isHidden(item))
    #expect(deletions.offer?.deleted == [toDo])
    #expect(try storedNote(noteID)?.orderedItems.map(\.text) == ["Book the room"])

    deletions.undo()
    await deletions.commit()

    #expect(!deletions.isHidden(item))
    #expect(try storedNote(noteID)?.orderedItems.map(\.text) == ["Book the room"])
  }

  @Test @MainActor func whenTheUndoWindowClosesTheToDoIsDeletedForGood() async throws {
    let noteID = try await readyNote()
    let toDo = try toDo(of: noteID)
    let deletions = Deletions(commands: commands, sleep: Self.closesAtOnce)

    deletions.delete([toDo], undoManager: nil, actionName: "Delete")
    for _ in 0..<200 where try storedNote(noteID)?.orderedItems.isEmpty == false {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(deletions.offer == nil)
    #expect(try storedNote(noteID)?.orderedItems.isEmpty == true)
    #expect(watch.notes.last?.items.isEmpty == true)
    #expect(deletions.hidden == [toDo])
    // The Note itself stays.
    #expect(try storedNote(noteID) != nil)
  }

  /// Stores a ready Note that says `transcript`, with `toDos`, soonest due
  /// first.
  @MainActor func store(
    _ title: String, saying transcript: String = "", toDos: [String] = [], in context: ModelContext
  ) -> Note {
    let note = Note(id: UUID())
    context.insert(note)
    note.title = title
    note.status = .ready
    note.segments = [
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 1_000, text: transcript)
    ]
    note.items = toDos.enumerated().map { position, toDo in
      Item(
        position: position,
        content: ItemContent(
          kind: .task, text: toDo, title: toDo, wristText: toDo, owner: .me,
          due: Date(timeIntervalSince1970: Double(position) * 86_400), confidence: 1,
          evidence: Evidence(segmentIDs: [], timestampMilliseconds: 0)))
    }
    return note
  }

  @Test @MainActor func aSeriesListsAndSearchesItsNotesAsTheNotesListDoes() throws {
    let context = ModelContext(container)
    let series = Series(eventID: "sync", title: "Design sync")
    context.insert(series)
    let budget = store("Budget", saying: "The budget slips to May.", in: context)
    let deleted = store("Old budget", saying: "The budget holds.", in: context)
    let silent = store("Budget silence", saying: " ", in: context)
    // Written once, waiting to be made again: its words are not searched.
    let waiting = store("Next budget", saying: "The budget again.", in: context)
    waiting.status = .queued
    for note in [budget, deleted, silent, waiting] { note.series = series }
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    deletions.delete([.note(deleted.id)], undoManager: nil, actionName: "Delete")

    #expect(
      Set(deletions.listed(series.orderedNotes).map(\.title))
        == ["Budget", "Budget silence", "Next budget"])
    // One in which nothing was heard says nothing to find.
    #expect(
      deletions.listed(series.orderedNotes, for: NoteSearch(text: "budget")).map(\.title)
        == ["Budget"])
  }

  @Test @MainActor func upNextRefillsWhenAToDoIsDeleted() throws {
    let context = ModelContext(container)
    let note = store("Launch", toDos: ["one", "two", "three", "four"], in: context)
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    #expect(deletions.upNext(in: [note]).map(\.title) == ["one", "two", "three"])

    deletions.delete(
      [.toDo(.task, position: 1, noteID: note.id)], undoManager: nil, actionName: "Delete")

    #expect(deletions.upNext(in: [note]).map(\.title) == ["one", "three", "four"])
    #expect(deletions.toDos(of: note).map(\.title) == ["one", "three", "four"])
  }

  @Test @MainActor func theWindowsUndoTakesTheDeletionBack() async throws {
    let noteID = try await readyNote()
    let toDo = try toDo(of: noteID)
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false

    undoManager.beginUndoGrouping()
    deletions.delete([toDo], undoManager: undoManager, actionName: "Delete")
    undoManager.endUndoGrouping()
    #expect(undoManager.canUndo)
    #expect(undoManager.undoActionName == "Delete")

    undoManager.undo()

    #expect(deletions.offer == nil)
    #expect(deletions.hidden.isEmpty)
    await deletions.commit()
    #expect(try storedNote(noteID)?.orderedItems.map(\.text) == ["Book the room"])
  }

  @Test @MainActor func onceTheUndoIsGoneTheWindowHasNothingToUndo() async throws {
    let noteID = try await readyNote()
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    undoManager.beginUndoGrouping()
    deletions.delete([.note(noteID)], undoManager: undoManager, actionName: "Delete")
    undoManager.endUndoGrouping()

    await deletions.commit()

    #expect(!undoManager.canUndo)
    #expect(try storedNote(noteID) == nil)
  }

  @Test @MainActor func withAssistiveTechnologyUndoWaitsForTheWearersNextAction() async throws {
    let noteID = try await readyNote()
    let toDo = try toDo(of: noteID)
    let deletions = Deletions(commands: commands, keepsOpen: { true }, sleep: Self.closesAtOnce)

    deletions.delete([toDo], undoManager: nil, actionName: "Delete")
    // Far longer than a window that closes at once.
    try await Task.sleep(for: .milliseconds(200))

    #expect(deletions.offer?.deleted == [toDo])
    #expect(try storedNote(noteID)?.orderedItems.count == 1)

    deletions.wearerMovedOn()
    for _ in 0..<200 where try storedNote(noteID)?.orderedItems.isEmpty == false {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(deletions.offer == nil)
    #expect(try storedNote(noteID)?.orderedItems.isEmpty == true)
  }

  @Test @MainActor func withoutAssistiveTechnologyTheNextActionLeavesTheUndoItsTime()
    async throws
  {
    let noteID = try await readyNote()
    let deletions = Deletions(commands: commands, sleep: Self.neverCloses)
    deletions.delete([.note(noteID)], undoManager: nil, actionName: "Delete")

    deletions.wearerMovedOn()

    #expect(deletions.offer?.deleted == [.note(noteID)])
    #expect(try storedNote(noteID) != nil)
  }
}
