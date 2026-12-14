import Foundation
import Testing

@testable import NoteKit

@Suite struct NoteStatusStoreTests {
  let store: NoteStatusStore

  init() {
    store = NoteStatusStore(
      file: FileManager.default.temporaryDirectory
        .appending(path: "NoteStatusStoreTests-\(UUID().uuidString)")
        .appending(path: "statuses.json"))
  }

  static func update(_ status: NoteStatus, minutesAgo: Double = 0, partial: Bool = false)
    -> NoteStatusUpdate
  {
    NoteStatusUpdate(
      noteID: UUID(),
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600 - minutesAgo * 60),
      status: status, isPartial: partial)
  }

  @Test func anEmptyStoreHasNothingInFlight() throws {
    #expect(try store.all().isEmpty)
  }

  @Test func eachStatusOfANoteIsKeptUntilTheNextReplacesIt() throws {
    var update = Self.update(.queued)
    try store.apply(update)
    #expect(try store.all() == [update])

    update.status = .processing
    try store.apply(update)
    #expect(try store.all() == [update])

    update.status = .failed
    try store.apply(update)
    #expect(try store.all() == [update])
  }

  @Test func aReadyNoteLeavesTheStore() throws {
    var update = Self.update(.processing)
    try store.apply(update)
    update.status = .ready
    try store.apply(update)

    #expect(try store.all().isEmpty)
  }

  @Test func theNewestNoteComesFirstAndThePartialFlagSurvives() throws {
    let old = Self.update(.queued, minutesAgo: 30)
    let new = Self.update(.failed, minutesAgo: 1, partial: true)
    try store.apply(old)
    try store.apply(new)

    #expect(try store.all() == [new, old])
  }

  @Test func removingANoteLeavesTheOthers() throws {
    let kept = Self.update(.queued)
    let gone = Self.update(.failed)
    try store.apply(kept)
    try store.apply(gone)
    try store.remove(noteID: gone.noteID)

    #expect(try store.all() == [kept])
  }
}
