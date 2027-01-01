import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

/// Saving, agreeing to and losing the OpenAI key, as the key's page, Settings
/// and onboarding drive it, and when the Notes that waited are started.
@MainActor @Suite struct EngineSetupTests {
  /// A Keychain that can refuse to be read or written.
  final class FailingKeyStore: KeyStore {
    struct Failure: Error {}
    let entries = InMemoryKeyStore()
    let fails = Changeable(false)

    func value(for account: String) throws -> String? {
      if fails.current { throw Failure() }
      return try entries.value(for: account)
    }

    func set(_ value: String?, for account: String) throws {
      if fails.current { throw Failure() }
      try entries.set(value, for: account)
    }
  }

  static let key = "sk-test-not-a-real-key"

  let keyStore = FailingKeyStore()
  let started = Changeable(0)
  let suite = UUID().uuidString
  let defaults: UserDefaults

  init() throws {
    defaults = try #require(UserDefaults(suiteName: suite))
  }

  /// An iPhone that transcribes and writes on its own unless told otherwise.
  func engineSetup(
    openAI reply: StubTransport.Reply = .response(status: 200, body: "{}"),
    transcribes: Bool = true, writes: AppleIntelligence = .available
  ) -> EngineSetup {
    let openAI = OpenAISetup(keyStore: keyStore)
    let suite = suite
    return EngineSetup(
      setup: openAI, keyCheck: OpenAIKeyCheck(transport: StubTransport([reply])),
      selection: EngineSelection(
        openAI: openAI,
        settings: { UserDefaults(suiteName: suite).map { .stored(in: $0) } ?? EngineSettings() },
        apple: { AppleCapabilities(transcription: transcribes, writing: writes) }),
      defaults: defaults
    ) { [started] in started.current += 1 }
  }

  @Test func aKeyOpenAIRefusesIsNotSaved() async throws {
    let setup = engineSetup(openAI: .response(status: 401, body: "{}"), transcribes: false)

    #expect(await !setup.accept(key: Self.key))

    #expect(setup.problem == .keyRefused)
    #expect(!setup.hasOpenAIKey)
    #expect(keyStore.entries.allValues.isEmpty)
    #expect(setup.block == .openAIKeyNeeded)
    #expect(started.current == 0)
  }

  @Test func aKeyIsSavedWhileOpenAICannotBeReached() async throws {
    let setup = engineSetup(openAI: .networkFailure, transcribes: false)

    #expect(await setup.accept(key: Self.key))

    #expect(setup.problem == nil)
    #expect(setup.hasOpenAIKey)
    #expect(setup.plans.transcription == .runs([.openAI]))
    #expect(setup.plans.writing == .runs([.apple, .openAI]))
    #expect(started.current == 1)
  }

  /// The Notes OpenAI refused the old key for are made with the new one,
  /// though the Engine was ready all along.
  @Test func aNewKeyStartsNotesThoughTheEngineWasReady() async throws {
    try OpenAISetup(keyStore: keyStore).accept(OpenAIDisclosure.current(), key: "sk-old")
    let setup = engineSetup()
    #expect(setup.isReady)

    #expect(await setup.accept(key: Self.key))

    #expect(started.current == 1)
  }

  @Test func agreeingToTheChangedDisclosureStartsWaitingNotesOnce() throws {
    try OpenAISetup(keyStore: keyStore).accept(OpenAIDisclosure.current(), key: Self.key)
    try keyStore.set(
      String(OpenAIDisclosure.currentVersion - 1), for: OpenAISetup.disclosureAccount)
    let setup = engineSetup()
    #expect(setup.needsAgreement)
    #expect(setup.block == .openAIAgreementNeeded)

    #expect(setup.agree())
    setup.refresh()

    #expect(!setup.needsAgreement)
    #expect(setup.isReady)
    #expect(started.current == 1)
  }

  @Test func whenTheKeychainCanBeReadAgainWaitingNotesStart() throws {
    try OpenAISetup(keyStore: keyStore).accept(OpenAIDisclosure.current(), key: Self.key)
    keyStore.fails.current = true
    let setup = engineSetup()
    #expect(setup.plans.transcription == .blocked(.openAIKeyUnreadable))
    #expect(setup.plans.writing == .blocked(.openAIKeyUnreadable))
    #expect(!setup.hasOpenAIKey)

    setup.refresh()
    #expect(started.current == 0)
    keyStore.fails.current = false
    setup.refresh()

    #expect(setup.isReady)
    #expect(setup.hasOpenAIKey)
    #expect(started.current == 1)
  }

  /// Without a key, an iPhone that cannot transcribe has no Engine that hears,
  /// so Settings has no Spoken Language to offer.
  @Test func automaticTranscriptionIsBlockedWhereTheIPhoneCannotAndThereIsNoKey() {
    let setup = engineSetup(transcribes: false)

    #expect(setup.plans.transcription == .blocked(.openAIKeyNeeded))
    #expect(setup.plans.writing == .runs([.apple]))
  }

  @Test func choosingAStageThatRunsIsStoredAndStartsWaitingNotes() {
    var chosen = EngineSettings()
    chosen.transcription = .openAI
    try? chosen.store(in: defaults)
    let setup = engineSetup()
    #expect(setup.block == .openAIKeyNeeded)

    setup.settings.transcription = .apple

    #expect(EngineSettings.stored(in: defaults).transcription == .apple)
    #expect(setup.plans.transcription == .runs([.apple]))
    #expect(started.current == 1)
  }
}
