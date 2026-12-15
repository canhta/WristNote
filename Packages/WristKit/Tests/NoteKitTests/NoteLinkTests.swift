import Foundation
import Testing

@testable import NoteKit

@Suite struct NoteLinkTests {
  @Test func aNoteLinkNamesTheNoteAndReadsBack() throws {
    let noteID = UUID()
    let url = try #require(NoteLink.url(for: noteID))

    #expect(url.absoluteString == "wristnote://note/\(noteID.uuidString)")
    #expect(NoteLink.noteID(in: url) == noteID)
  }

  @Test func otherURLsAreNotNoteLinks() throws {
    let other = [
      "https://example.com/note/\(UUID().uuidString)",
      "wristnote://settings",
      "wristnote://note/not-a-note-id",
    ]
    for text in other {
      #expect(NoteLink.noteID(in: try #require(URL(string: text))) == nil)
    }
  }

  @Test func everyKindOfItemHasAHeadingInReadingOrder() {
    #expect(
      ItemKind.allCases.map(\.heading) == [
        "Commitments", "Asks", "Follow-ups", "Decisions", "Key Points", "Terms",
        "Review Questions", "Tasks", "Open Questions",
      ])
  }
}
