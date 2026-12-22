import CryptoKit
import Foundation
import Testing

@testable import EngineKit

@Suite struct OpenAIDisclosureTests {
  static let english = Locale(identifier: "en")
  static let vietnamese = Locale(identifier: "vi")

  /// The wording the Wearer accepts. Splitting it into facts must not change it.
  static let acceptedWording = """
    With your own OpenAI key, every Recording’s audio is sent from this iPhone \
    to OpenAI to be transcribed, and its transcript is sent to OpenAI to write \
    the Note. OpenAI bills your key for this. WristNote has no server and \
    never sees your audio, your transcripts or your key. Your key stays in this \
    iPhone’s Keychain and is never synced or shown again.
    """

  @Test func theDisclosureIsThreeFactsAboutWhatIsSentWhoBillsAndWhereTheKeyLives() {
    let facts = OpenAIDisclosure.current(in: Self.english).facts
    #expect(facts.map(\.title) == ["What is sent", "Who bills it", "Where your key lives"])
  }

  @Test func theFactsKeepTheAcceptedWordingWordForWord() {
    let facts = OpenAIDisclosure.current(in: Self.english).facts
    #expect(facts.map(\.text).joined(separator: " ") == Self.acceptedWording)
  }

  @Test func eachFactIsShortInBothLanguages() {
    for locale in [Self.english, Self.vietnamese] {
      for fact in OpenAIDisclosure.current(in: locale).facts {
        #expect(fact.text.split(separator: " ").count <= 40, "\(fact.title) is too long")
      }
    }
  }

  @Test func theVietnameseDisclosureSaysTheSameThreeFacts() {
    let disclosure = OpenAIDisclosure.current(in: Self.vietnamese)
    #expect(disclosure.title == "Âm thanh của bạn được gửi đến OpenAI")
    #expect(
      disclosure.facts.map(\.title) == [
        "Những gì được gửi", "Ai tính phí", "Khóa của bạn nằm ở đâu",
      ])
    #expect(
      disclosure.facts.allSatisfy { $0.text.contains("OpenAI") || $0.text.contains("Keychain") })
    #expect(disclosure.facts.map(\.text).joined().contains("WristNote không có máy chủ"))
  }

  /// A changed disclosure asks the Wearer again, in both languages at once:
  /// change a text and this digest, and `OpenAIDisclosure.currentVersion`
  /// with it.
  @Test func bothLanguagesChangeTogetherWithTheVersion() {
    let words = [Self.english, Self.vietnamese].flatMap { locale in
      let disclosure = OpenAIDisclosure.current(in: locale)
      return [disclosure.title] + disclosure.facts.flatMap { [$0.title, $0.text] }
    }
    let digest = SHA256.hash(data: Data(words.joined(separator: "\n").utf8))
      .map { String(format: "%02x", $0) }.joined()
    #expect(
      OpenAIDisclosure.currentVersion == 2
        && digest == "edc1eddae68111fb3008dd70536be7b33b96fcf8ced309e59f8d5b1c40ab632e",
      "the disclosure changed (\(digest)): bump OpenAIDisclosure.currentVersion")
  }
}
