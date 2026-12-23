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

  @Test(arguments: SetupRemedy.allCases)
  func aNoteLinkCanOpenARemedyOverItsNote(_ remedy: SetupRemedy) throws {
    let noteID = UUID()
    let url = try #require(NoteLink.url(for: noteID, opening: remedy))

    #expect(NoteLink.noteID(in: url) == noteID)
    #expect(NoteLink.remedy(in: url) == remedy)
    #expect(NoteLink.remedy(in: try #require(NoteLink.url(for: noteID))) == nil)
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
}
