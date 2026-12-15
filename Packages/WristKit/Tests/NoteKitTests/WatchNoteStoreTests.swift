import Foundation
import Testing

@testable import NoteKit

/// The Watch's own list of Notes the iPhone sent it.
@Suite struct WatchNoteStoreTests {
  let file: URL

  init() {
    file = FileManager.default.temporaryDirectory
      .appending(path: "WatchNoteStoreTests-\(UUID().uuidString)")
      .appending(path: "notes.json")
  }

  static func summary(_ title: String, minutesAgo: Double) -> WatchNote {
    WatchNote(
      noteID: UUID(),
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600 - minutesAgo * 60),
      title: title,
      oneLiner: "One line.",
      mode: .memo,
      isPartial: false,
      items: []
    )
  }

  @Test func anEmptyStoreHasNoNotes() throws {
    #expect(try WatchNoteStore(file: file).recent(3).isEmpty)
  }

  @Test func theThreeMostRecentNotesComeNewestFirst() throws {
    let store = WatchNoteStore(file: file)
    for (title, minutes) in [("B", 20.0), ("D", 1), ("A", 30), ("C", 10)] {
      try store.save(Self.summary(title, minutesAgo: minutes))
    }

    #expect(try store.recent(3).map(\.title) == ["D", "C", "B"])
  }

  @Test func aNoteSentAgainReplacesTheOldCopy() throws {
    let store = WatchNoteStore(file: file)
    let first = Self.summary("Draft", minutesAgo: 5)
    try store.save(first)
    var again = first
    again.title = "Deck for Lan"
    try store.save(again)

    #expect(try store.recent(3).map(\.title) == ["Deck for Lan"])
  }

  @Test func aStatusReplacesAnEarlierStatusButNeverAReadyNote() throws {
    let store = WatchNoteStore(file: file)
    var note = Self.summary("", minutesAgo: 5)
    note.status = .failed
    try store.save(note)
    note.status = .processing
    try store.save(note)
    #expect(try store.recent(3).map(\.status) == [.processing])

    note.status = .ready
    note.title = "Deck for Lan"
    try store.save(note)
    note.status = .queued
    note.title = ""
    try store.save(note)

    #expect(try store.recent(3).map(\.status) == [.ready])
    #expect(try store.recent(3).map(\.title) == ["Deck for Lan"])
  }

  @Test func aDeliveryResultIsKeptWithItsNoteAndTheNewestReplacesTheOlder() throws {
    let store = WatchNoteStore(file: file)
    let note = Self.summary("Deck for Lan", minutesAgo: 5)
    try store.save(note)

    try store.record(DeliveryResult(noteID: note.noteID, destination: .reminders, outcome: .failed))
    #expect(
      try WatchNoteStore(file: file).recent(3).first?.deliveries == [
        DeliveryResult(noteID: note.noteID, destination: .reminders, outcome: .failed)
      ])

    try store.record(
      DeliveryResult(noteID: note.noteID, destination: .reminders, outcome: .delivered))
    #expect(
      try store.recent(3).first?.deliveries == [
        DeliveryResult(noteID: note.noteID, destination: .reminders, outcome: .delivered)
      ])
  }

  @Test func aNoteSentAgainKeepsItsDeliveryResults() throws {
    let store = WatchNoteStore(file: file)
    let note = Self.summary("Draft", minutesAgo: 5)
    try store.save(note)
    try store.record(
      DeliveryResult(noteID: note.noteID, destination: .reminders, outcome: .delivered))

    var again = note
    again.title = "Deck for Lan"
    try store.save(again)

    #expect(try store.recent(3).map(\.title) == ["Deck for Lan"])
    #expect(
      try store.recent(3).first?.deliveries == [
        DeliveryResult(noteID: note.noteID, destination: .reminders, outcome: .delivered)
      ])
  }

  @Test func aDeliveryResultForANoteTheWatchDoesNotHoldIsIgnored() throws {
    let store = WatchNoteStore(file: file)

    try store.record(DeliveryResult(noteID: UUID(), destination: .reminders, outcome: .delivered))

    #expect(try store.recent(3).isEmpty)
  }

  @Test func aDeletedNoteIsGoneAndTheNextOneMovesUp() throws {
    let store = WatchNoteStore(file: file)
    let notes = [("A", 30.0), ("B", 20), ("C", 10), ("D", 1)].map {
      Self.summary($0.0, minutesAgo: $0.1)
    }
    for note in notes { try store.save(note) }

    try store.delete(noteID: notes[3].noteID)

    #expect(try store.recent(3).map(\.title) == ["C", "B", "A"])
  }

  @Test func notesSurviveReopeningTheStore() throws {
    try WatchNoteStore(file: file).save(Self.summary("Kept", minutesAgo: 1))

    #expect(try WatchNoteStore(file: file).recent(3).map(\.title) == ["Kept"])
  }
}
