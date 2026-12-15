import Foundation
import NoteKit
import SwiftData
import Testing

@testable import DestinationKit

/// What the Shortcuts actions "Get latest Note" and "Get Notes in Series"
/// return, read from the stored Notes.
@Suite struct ShortcutsNotesTests {
  let container: ModelContainer
  let notes: ShortcutsNotes
  let monday = Date(timeIntervalSince1970: 1_800_000_000)

  init() throws {
    container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    notes = ShortcutsNotes(modelContainer: container)
  }

  @MainActor @discardableResult
  func store(
    _ title: String, day: Int, status: NoteStatus = .ready, in series: Series? = nil,
    items: [ItemContent] = []
  ) throws -> Note {
    let note = Note(id: UUID(), recordedAt: monday.addingTimeInterval(Double(day) * 86_400))
    note.title = title
    note.oneLiner = "About \(title)."
    note.status = status
    note.mode = .meeting
    note.items = items.enumerated().map { Item(position: $0.offset, content: $0.element) }
    container.mainContext.insert(note)
    note.series = series
    try container.mainContext.save()
    return note
  }

  @MainActor func series(_ title: String) throws -> Series {
    let series = Series(eventID: title, title: title)
    container.mainContext.insert(series)
    try container.mainContext.save()
    return series
  }

  static let commitment = ItemContent(
    kind: .commitment, text: "Send Lan the deck.", wristText: "Send Lan the deck",
    owner: .me, due: nil, confidence: 0.9,
    evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0))

  @Test @MainActor func theLatestNoteIsTheNewestReadyOne() async throws {
    try store("Old", day: 0)
    let newest = try store("Newest", day: 2)
    try store("Still processing", day: 3, status: .processing)

    let latest = try #require(try await notes.latest())

    #expect(latest.id == newest.id)
    #expect(latest.title == "Newest")
    #expect(latest.oneLiner == "About Newest.")
    #expect(latest.mode == .meeting)
    #expect(latest.recordedAt == newest.recordedAt)
  }

  @Test @MainActor func theLatestNoteCarriesItsItemsAndAReadableText() async throws {
    try store("Planning", day: 1, items: [Self.commitment])

    let latest = try #require(try await notes.latest())

    #expect(latest.items == [Self.commitment])
    #expect(latest.text.contains("Planning"))
    #expect(latest.text.contains("Commitments"))
    #expect(latest.text.contains("Send Lan the deck."))
  }

  @Test @MainActor func theLatestNoteIsNilWhenNoNoteIsReady() async throws {
    try store("Queued", day: 1, status: .queued)

    #expect(try await notes.latest() == nil)
  }

  @Test @MainActor func notesInASeriesAreItsReadyNotesNewestFirst() async throws {
    let sync = try series("Design sync")
    let standup = try series("Standup")
    let first = try store("Sync 1", day: 0, in: sync)
    let second = try store("Sync 2", day: 7, in: sync)
    try store("Sync 3", day: 14, status: .failed, in: sync)
    try store("Standup 1", day: 1, in: standup)
    try store("Loose", day: 2)

    let inSeries = try await notes.notes(inSeries: sync.id)

    #expect(inSeries.map(\.id) == [second.id, first.id])
    #expect(inSeries.allSatisfy { $0.seriesTitle == "Design sync" })
  }

  @Test @MainActor func aSeriesWithNoReadyNotesGivesNone() async throws {
    let empty = try series("Empty")

    #expect(try await notes.notes(inSeries: empty.id).isEmpty)
    #expect(try await notes.notes(inSeries: UUID()).isEmpty)
  }

  @Test @MainActor func theSeriesToChooseFromAreListedByTitle() async throws {
    let standup = try series("Standup")
    let sync = try series("Design sync")

    #expect(
      try await notes.allSeries() == [
        SeriesChoice(id: sync.id, title: "Design sync"),
        SeriesChoice(id: standup.id, title: "Standup"),
      ])
  }

  @Test @MainActor func notesAreLookedUpByIDAndTheNewestSuggested() async throws {
    let one = try store("One", day: 0)
    let two = try store("Two", day: 1)
    try store("Pending", day: 2, status: .queued)

    #expect(try await notes.notes(ids: [one.id, UUID()]).map(\.id) == [one.id])
    #expect(try await notes.recent(limit: 1).map(\.id) == [two.id])
  }
}
