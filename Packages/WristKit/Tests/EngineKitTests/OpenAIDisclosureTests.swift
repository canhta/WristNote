import Testing

@testable import EngineKit

@Suite struct OpenAIDisclosureTests {
  /// The wording the Wearer accepts. Splitting it into facts must not change it.
  static let acceptedWording = """
    With your own OpenAI key, every Recording's audio is sent from this iPhone \
    to OpenAI to be transcribed, and its transcript is sent to OpenAI to write \
    the Note. OpenAI bills your key for this. WristNote has no server and \
    never sees your audio, your transcripts or your key. Your key stays in this \
    iPhone's Keychain and is never synced or shown again.
    """

  @Test func theDisclosureIsThreeFactsAboutWhatIsSentWhoBillsAndWhereTheKeyLives() {
    let facts = OpenAIDisclosure.current.facts
    #expect(facts.map(\.title) == ["What is sent", "Who bills it", "Where your key lives"])
  }

  @Test func theFactsKeepTheAcceptedWordingWordForWord() {
    let facts = OpenAIDisclosure.current.facts
    #expect(facts.map(\.text).joined(separator: " ") == Self.acceptedWording)
  }

  @Test func eachFactIsShort() {
    for fact in OpenAIDisclosure.current.facts {
      #expect(fact.text.split(separator: " ").count <= 30, "\(fact.title) is too long")
    }
  }
}
