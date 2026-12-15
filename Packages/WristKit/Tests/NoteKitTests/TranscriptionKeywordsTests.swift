import Foundation
import Testing

@testable import NoteKit

@Suite struct TranscriptionKeywordsTests {
  @Test func theWearersNameThenAttendeesThenVocabularyThenLearnedTermsInThatOrder() {
    let keywords = TranscriptionKeywords.make(
      wearerName: "Huy",
      attendees: ["Lan", "Minh"],
      vocabulary: ["Kubernetes", "WristNote"],
      learnedTerms: ["Thuy", "kubectl"]
    )

    #expect(keywords == ["Huy", "Lan", "Minh", "Kubernetes", "WristNote", "Thuy", "kubectl"])
  }

  @Test func atMostFiftyKeywordsAndTheEarliestGroupsWinWhenThereAreMore() {
    let vocabulary = (1...60).map { "term\($0)" }

    let keywords = TranscriptionKeywords.make(
      wearerName: "Huy", attendees: ["Lan"], vocabulary: vocabulary, learnedTerms: ["Thuy"])

    #expect(keywords.count == 50)
    #expect(Array(keywords.prefix(3)) == ["Huy", "Lan", "term1"])
    #expect(keywords.last == "term48")
    #expect(!keywords.contains("Thuy"))
  }

  @Test func eachKeywordIsOneLineWithoutAngleBracketsOrBlankEntries() {
    let keywords = TranscriptionKeywords.make(
      wearerName: "  ",
      attendees: ["Lan\nNguyen", "<Minh>", "Thu\r\nHa", "\n"],
      vocabulary: ["a<b>c", "  padded  "],
      learnedTerms: []
    )

    #expect(keywords == ["Lan Nguyen", "Minh", "Thu Ha", "abc", "padded"])
  }

  @Test func aTermAlreadyListedIsNotRepeatedWhateverItsCase() {
    let keywords = TranscriptionKeywords.make(
      wearerName: "Lan",
      attendees: ["lan", "LAN "],
      vocabulary: ["Lan"],
      learnedTerms: ["Minh", "minh"]
    )

    #expect(keywords == ["Lan", "Minh"])
  }

  @Test func aTermToLearnIsSanitisedTheSameWay() {
    #expect(TranscriptionKeywords.sanitised("  <Nguyen>\nVan ") == "Nguyen Van")
    #expect(TranscriptionKeywords.sanitised(" <> \n") == nil)
  }

  @Test func vietnameseTermsKeepTheirDiacriticsAndAreNotMergedWithPlainSpellings() {
    let keywords = TranscriptionKeywords.make(
      wearerName: "Nguyễn Văn Đạt",
      attendees: ["Đạt", "Dat", "ĐẠT"],
      vocabulary: ["Phở Thìn"],
      learnedTerms: []
    )

    #expect(keywords == ["Nguyễn Văn Đạt", "Đạt", "Dat", "Phở Thìn"])
  }
}
