import Foundation
import Testing

@testable import EvalKit

@Suite struct TranscriptTokensTests {
  @Test func tokensAreLowerCaseWordsWithoutPunctuation() {
    #expect(
      TranscriptTokens.tokens("Hi Huy, it's 8% — OK?", folded: false)
        == ["hi", "huy", "it's", "8%", "ok"])
  }

  @Test func precomposedAndDecomposedVietnameseAreTheSameTokens() {
    let precomposed = "Thảo"
    let decomposed = "Tha\u{0309}o"
    #expect(precomposed.unicodeScalars.count != decomposed.unicodeScalars.count)
    #expect(
      TranscriptTokens.tokens(precomposed, folded: false)
        == TranscriptTokens.tokens(decomposed, folded: false))
  }

  @Test func foldingDropsDiacriticsAndFoldsDToD() {
    #expect(TranscriptTokens.tokens("Đất nước Việt", folded: true) == ["dat", "nuoc", "viet"])
    #expect(TranscriptTokens.tokens("Đất nước Việt", folded: false) == ["đất", "nước", "việt"])
  }
}

@Suite struct TokenAlignmentTests {
  @Test func countsSubstitutionsDeletionsAndInsertions() {
    // the cat sat on the mat → the bat sat the mat today
    let steps = TokenAlignment.align(
      reference: ["the", "cat", "sat", "on", "the", "mat"],
      hypothesis: ["the", "bat", "sat", "the", "mat", "today"])
    let counts = ErrorCounts(steps)
    #expect(counts.substitutions == 1)
    #expect(counts.deletions == 1)
    #expect(counts.insertions == 1)
    #expect(counts.referenceTokens == 6)
    #expect(counts.rate == 0.5)
  }

  @Test func anEmptyHypothesisDeletesEveryReferenceToken() {
    let counts = ErrorCounts(TokenAlignment.align(reference: ["a", "b"], hypothesis: []))
    #expect(
      counts == ErrorCounts(substitutions: 0, deletions: 2, insertions: 0, referenceTokens: 2))
  }

  @Test func aRateOverAnEmptyReferenceIsZeroOnlyWhenNothingWasInserted() {
    #expect(ErrorCounts(TokenAlignment.align(reference: [], hypothesis: [])).rate == 0)
    #expect(ErrorCounts(TokenAlignment.align(reference: [], hypothesis: ["x"])).rate == 1)
  }

  @Test func everyReferenceTokenAppearsOnceInOrder() {
    let steps = TokenAlignment.align(reference: ["a", "b", "c"], hypothesis: ["x", "c", "y"])
    #expect(steps.compactMap(\.referenceIndex) == [0, 1, 2])
  }
}

@Suite struct TranscriptionScoreTests {
  @Test func englishIsScoredByWordErrorRate() {
    let score = TranscriptionScore(
      reference: [ReferenceLine(language: .english, text: "I'll send the deck to Lan.")],
      hypothesis: "I'll send a deck to Lan", entities: [])
    #expect(
      score.english
        == ErrorCounts(substitutions: 1, deletions: 0, insertions: 0, referenceTokens: 6))
    #expect(score.wordErrorRate == 1.0 / 6)
    #expect(score.syllableErrorRate == nil)
  }

  @Test func vietnameseIsScoredBySyllablesWithAndWithoutTones() {
    // A tone error (mai → mái) and a dropped syllable (nay).
    let score = TranscriptionScore(
      reference: [ReferenceLine(language: .vietnamese, text: "Chiều nay gửi cho chị Mai.")],
      hypothesis: "chiều gửi cho chị mái", entities: [])
    #expect(
      score.vietnamese
        == ErrorCounts(substitutions: 1, deletions: 1, insertions: 0, referenceTokens: 6))
    #expect(
      score.vietnameseFolded
        == ErrorCounts(substitutions: 0, deletions: 1, insertions: 0, referenceTokens: 6))
    #expect(score.syllableErrorRate == 2.0 / 6)
    #expect(score.foldedSyllableErrorRate == 1.0 / 6)
    #expect(score.wordErrorRate == nil)
  }

  @Test func mixedSpeechIsScoredPerLanguageThroughOneAlignment() {
    let score = TranscriptionScore(
      reference: [
        ReferenceLine(language: .english, text: "Send the deck."),
        ReferenceLine(language: .vietnamese, text: "Gửi cho anh Tuấn."),
      ],
      hypothesis: "Send the desk. Gửi cho anh Tuan.", entities: [])
    #expect(score.english.substitutions == 1)
    #expect(score.english.referenceTokens == 3)
    #expect(score.vietnamese.substitutions == 1)
    #expect(score.vietnamese.referenceTokens == 4)
    #expect(score.vietnameseFolded.substitutions == 0)
    #expect(score.overall.referenceTokens == 7)
    #expect(score.overall.substitutions == 2)
  }

  @Test func anInsertionCountsForTheLanguageOfTheTokenBeforeIt() {
    let score = TranscriptionScore(
      reference: [
        ReferenceLine(language: .vietnamese, text: "xin chào"),
        ReferenceLine(language: .english, text: "hello there"),
      ],
      hypothesis: "xin chào ạ hello there", entities: [])
    #expect(score.vietnamese.insertions == 1)
    #expect(score.english.insertions == 0)
  }

  @Test func keyEntitiesAreRecalledAsWholeWordsWithAnyAlternative() {
    let score = TranscriptionScore(
      reference: [ReferenceLine(language: .english, text: "Thao wants eight percent by Friday.")],
      hypothesis: "Tao wants 8% by Friday.",
      entities: [
        GoldEntity(kind: .name, text: "Thảo|Thao"),
        GoldEntity(kind: .amount, text: "eight percent|8%"),
        GoldEntity(kind: .date, text: "Friday"),
        GoldEntity(kind: .date, text: "Fri"),
      ])
    #expect(score.entities == 4)
    // "Tao" is not Thao; "Fri" is not a whole word of "Friday".
    #expect(score.entitiesFound == 2)
    #expect(score.entityRecall == 0.5)
    #expect(score.missedEntities == ["Thảo|Thao", "Fri"])
  }

  @Test func noEntitiesRecallsEverything() {
    let score = TranscriptionScore(
      reference: [ReferenceLine(language: .english, text: "hello")], hypothesis: "hello",
      entities: [])
    #expect(score.entityRecall == 1)
  }

  @Test func scoresAddUp() {
    let one = TranscriptionScore(
      reference: [ReferenceLine(language: .english, text: "a b")], hypothesis: "a",
      entities: [GoldEntity(kind: .name, text: "a")])
    let two = TranscriptionScore(
      reference: [ReferenceLine(language: .english, text: "c d")], hypothesis: "c d",
      entities: [GoldEntity(kind: .name, text: "z")])
    let total = TranscriptionScore.total([one, two])
    #expect(
      total.english
        == ErrorCounts(substitutions: 0, deletions: 1, insertions: 0, referenceTokens: 4))
    #expect(total.entities == 2)
    #expect(total.entitiesFound == 1)
  }
}
