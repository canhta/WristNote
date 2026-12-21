import Testing

@testable import NoteKit

/// How many matches Correct a Word says it will change: the whole words a
/// correction replaces, and no others.
@Suite struct TextMatchingTests {
  @Test func wholeWordsAreCountedAsACorrectionReplacesThem() {
    let text = "Lan, Lana and Lan. lan"
    #expect(text.wholeWordCount(of: "Lan") == 2)
    #expect(text.wholeWordCount(of: "Lann") == 0)
    #expect(text.wholeWordCount(of: "") == 0)
  }
}
