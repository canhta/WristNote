import Foundation
import SwiftData
import Testing

@testable import NoteKit

/// Search and the Mode filter: a query in, the Notes the Wearer should see out.
@Suite struct NoteSearchTests {
  static func note(
    _ title: String, mode: Mode = .memo, oneLiner: String = "", transcript: [String] = [],
    items: [String] = [], event: String? = nil
  ) -> Note {
    let note = Note(id: UUID())
    note.title = title
    note.oneLiner = oneLiner
    note.mode = mode
    note.segments = transcript.enumerated().map {
      Segment(
        id: $0.offset, startMilliseconds: $0.offset * 1000, durationMilliseconds: 1000,
        text: $0.element)
    }
    note.items = items.enumerated().map { index, text in
      Item(
        position: index,
        content: ItemContent(
          kind: .keyPoint, text: text, wristText: text, owner: .unknown, due: nil, confidence: 1,
          evidence: Evidence(segmentIDs: [], timestampMilliseconds: 0)))
    }
    note.calendarEvent = event.map { CalendarContext(title: $0, attendees: []) }
    return note
  }

  let budget = note(
    "Budget review", mode: .meeting, transcript: ["We agreed the Q1 budget slips to May."])
  let deck = note(
    "Revised deck", mode: .memo, oneLiner: "Send Lan the deck",
    transcript: ["I'll send Lan the revised deck."])
  let physics = note(
    "Entropy", mode: .lecture, transcript: ["Entropy never decreases in a closed system."])

  var all: [Note] { [budget, deck, physics] }

  @Test func anEmptyQueryKeepsEveryNoteInItsOrder() {
    #expect(
      NoteSearch().results(from: all).map(\.title) == ["Budget review", "Revised deck", "Entropy"])
  }

  @Test func findsAWordSaidInTheTranscript() {
    #expect(NoteSearch(text: "closed system").results(from: all).map(\.title) == ["Entropy"])
  }

  @Test func findsAWordInTheTitleOneLinerItemsAndEvent() {
    let titled = Self.note("Quarterly plan")
    let summarised = Self.note("A", oneLiner: "Quarterly numbers")
    let itemised = Self.note("B", items: ["Email the quarterly report"])
    let scheduled = Self.note("C", event: "Quarterly sync")
    let other = Self.note("D", transcript: ["nothing relevant"])

    let found = NoteSearch(text: "quarterly").results(from: [
      titled, summarised, itemised, scheduled, other,
    ])

    #expect(found.map(\.title) == ["Quarterly plan", "A", "B", "C"])
  }

  @Test func everyWordOfTheQueryMustMatchSomewhereInTheNote() {
    #expect(NoteSearch(text: "budget May").results(from: all).map(\.title) == ["Budget review"])
    #expect(NoteSearch(text: "budget Lan").results(from: all).isEmpty)
  }

  @Test func ignoresCaseAccentsAndSurroundingSpace() {
    let vietnamese = Self.note("Họp", transcript: ["Đặt phòng họp cho Nguyễn vào thứ Năm."])

    #expect(NoteSearch(text: "  NGUYEN ").results(from: [vietnamese]).count == 1)
    #expect(NoteSearch(text: "dat phong").results(from: [vietnamese]).count == 1)
    #expect(NoteSearch(text: "thứ năm").results(from: [vietnamese]).count == 1)
  }

  @Test func theModeFilterKeepsOnlyThatMode() {
    #expect(NoteSearch(mode: .meeting).results(from: all).map(\.title) == ["Budget review"])
    #expect(NoteSearch(mode: .lecture).results(from: all).map(\.title) == ["Entropy"])
  }

  @Test func theModeFilterAndTheQueryBothApply() {
    #expect(
      NoteSearch(text: "deck", mode: .memo).results(from: all).map(\.title) == ["Revised deck"])
    #expect(NoteSearch(text: "deck", mode: .meeting).results(from: all).isEmpty)
  }

  @Test func aQueryOfOnlySpaceIsNoQuery() {
    #expect(NoteSearch(text: "   ").results(from: all).count == 3)
    #expect(NoteSearch(text: "   ").isEmpty)
  }
}
