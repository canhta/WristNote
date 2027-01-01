import Foundation
import NoteKit
import Synchronization
import Testing
import WristKitTestSupport

@testable import EngineKit

@Suite struct EngineSelectionTests {
  private static let reasons: [AppleIntelligence.Reason] = [
    .deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady,
  ]

  private static func selection(
    transcription: StageSetting = .automatic, writing: WritingSetting = .automatic,
    onDeviceTranscription: Bool = true, appleIntelligence: AppleIntelligence = .available,
    openAIKey: Bool = false, spokenLanguage: SpokenLanguage = .english,
    heard: Changeable<[SpokenLanguage]> = Changeable([])
  ) throws -> EngineSelection {
    let setup = OpenAISetup(keyStore: InMemoryKeyStore())
    if openAIKey { try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key") }
    return EngineSelection(
      openAI: setup,
      settings: {
        EngineSettings(
          transcription: transcription, writing: writing, spokenLanguage: spokenLanguage)
      },
      apple: {
        AppleCapabilities(transcription: onDeviceTranscription, writing: appleIntelligence)
      },
      appleEngine: { language in
        heard.current.append(language)
        return AppleEngine(
          transcriber: ScriptedTranscriber(speech: [:]), model: ScriptedLanguageModel([]),
          spokenLanguage: language)
      })
  }

  private static func names(_ engine: StagedEngine) -> [[EngineName]] {
    [engine.transcription.map(\.name), engine.writing.map(\.name)]
  }

  @Test func automaticRunsBothStagesOnTheIPhoneWithoutAKey() throws {
    let selection = try Self.selection()

    #expect(try Self.names(selection.engine()) == [[.apple], [.apple]])
  }

  /// #107: Apple's transcriber heard Vietnamese as English nonsense, and a
  /// stage that "succeeds" never falls back. With a key, Automatic
  /// transcribes on OpenAI (#21/#98: Item keyword score 64.9% vs 29.6%,
  /// Vietnamese SyER 4.3% vs 32.6%) and still writes on Apple first.
  @Test func automaticWithAKeyTranscribesWithOpenAIAndWritesOnAppleFirst() throws {
    let selection = try Self.selection(openAIKey: true)

    #expect(try Self.names(selection.engine()) == [[.openAI], [.apple, .openAI]])
  }

  @Test(arguments: reasons)
  func automaticWritesWithOpenAIWhenAppleIntelligenceCannot(_ reason: AppleIntelligence.Reason)
    throws
  {
    let withKey = try Self.selection(appleIntelligence: .unavailable(reason), openAIKey: true)
    let withoutKey = try Self.selection(appleIntelligence: .unavailable(reason))

    #expect(try Self.names(withKey.engine()) == [[.openAI], [.openAI]])
    #expect(throws: EngineSelection.Block.openAIKeyNeeded) { try withoutKey.engine() }
    #expect(try withoutKey.plans().writing == .blocked(.openAIKeyNeeded))
    #expect(try withoutKey.plans().transcription == .runs([.apple]))
  }

  @Test func automaticTranscribesWithOpenAIWhereTheIPhoneCannot() throws {
    let selection = try Self.selection(onDeviceTranscription: false, openAIKey: true)

    #expect(try Self.names(selection.engine()) == [[.openAI], [.apple, .openAI]])
    #expect(
      try Self.selection(onDeviceTranscription: false).plans().block == .openAIKeyNeeded)
  }

  @Test func eachStageIsChosenApart() throws {
    let openAIHearsAppleWrites = try Self.selection(
      transcription: .openAI, writing: .apple, openAIKey: true)
    let appleHearsOpenAIWrites = try Self.selection(
      transcription: .apple, writing: .openAI, openAIKey: true)

    #expect(try Self.names(openAIHearsAppleWrites.engine()) == [[.openAI], [.apple]])
    #expect(try Self.names(appleHearsOpenAIWrites.engine()) == [[.apple], [.openAI]])
  }

  @Test func appleNeverFallsBackAndSaysWhyItCannotRun() throws {
    #expect(
      try Self.selection(
        writing: .apple, appleIntelligence: .unavailable(.modelNotReady),
        openAIKey: true
      ).plans().block == .appleIntelligenceUnavailable(.modelNotReady))
    #expect(
      try Self.selection(transcription: .apple, onDeviceTranscription: false, openAIKey: true)
        .plans().block == .onDeviceTranscriptionUnavailable)
    #expect(throws: EngineSelection.Block.appleIntelligenceUnavailable(.modelNotReady)) {
      try Self.selection(writing: .apple, appleIntelligence: .unavailable(.modelNotReady)).engine()
    }
  }

  @Test func transcriptOnlyNeedsNothingToWriteWith() throws {
    let alone = try Self.selection(
      writing: .transcriptOnly, appleIntelligence: .unavailable(.deviceNotEligible))
    let withKey = try Self.selection(writing: .transcriptOnly, openAIKey: true)

    #expect(try alone.plans().writing == .off)
    #expect(try alone.plans().block == nil)
    #expect(try Self.names(alone.engine()) == [[.apple], []])
    #expect(try Self.names(withKey.engine()) == [[.openAI], []])
  }

  @Test func openAINeedsTheKey() throws {
    #expect(try Self.selection(transcription: .openAI).plans().block == .openAIKeyNeeded)
    #expect(throws: EngineSelection.Block.openAIKeyNeeded) {
      try Self.selection(writing: .openAI).engine()
    }
  }

  /// OpenAI shows a key only once: a key saved under an older disclosure is
  /// kept, its stages wait, and agreeing to the current text runs them with
  /// the same key.
  @Test func aKeySavedUnderAnOlderDisclosureWaitsForAgreementAndIsKept() throws {
    let keyStore = InMemoryKeyStore()
    let setup = OpenAISetup(keyStore: keyStore)
    try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key")
    try keyStore.set(
      String(OpenAIDisclosure.currentVersion - 1), for: OpenAISetup.disclosureAccount)
    let selection = EngineSelection(
      openAI: setup, settings: { EngineSettings() },
      apple: { AppleCapabilities(transcription: true, writing: .available) })

    #expect(try setup.needsAgreement())
    #expect(try selection.plans().block == .openAIAgreementNeeded)
    #expect(throws: EngineSelection.Block.openAIAgreementNeeded) { try selection.engine() }

    try setup.agree(to: OpenAIDisclosure.current())

    #expect(try !setup.needsAgreement())
    #expect(try Self.names(selection.engine()) == [[.openAI], [.apple, .openAI]])
    #expect(try keyStore.value(for: OpenAISetup.keyAccount) == "sk-test-not-a-real-key")
  }

  @Test func eachBlockSaysWhyAndOffersItsOwnRemedy() {
    let english = Locale(identifier: "en_US")
    let vietnamese = Locale(identifier: "vi_VN")
    let said: [(EngineSelection.Block, waits: String, why: String, remedy: SetupRemedy)] = [
      (
        .openAIKeyNeeded, "Waiting for your key", "This Note needs your OpenAI key.", .addKey
      ),
      (
        .openAIAgreementNeeded, "Needs your OK to use OpenAI",
        "What’s sent to OpenAI has changed.", .review
      ),
      (
        .openAIKeyUnreadable, "Waiting to read your key", "Couldn’t read your OpenAI key.",
        .openSettings
      ),
      (
        .appleIntelligenceUnavailable(.modelNotReady), "Waiting for Apple Intelligence",
        "Apple Intelligence can’t write Notes now.", .openSettings
      ),
      (
        .onDeviceTranscriptionUnavailable, "Waiting for transcription",
        "This iPhone can’t transcribe on its own.", .openSettings
      ),
    ]
    for (block, waits, why, remedy) in said {
      #expect(block.waitingText(in: english) == waits)
      #expect(block.reason(in: english) == why)
      #expect(block.remedy == remedy)
    }
    let agreement = EngineSelection.Block.openAIAgreementNeeded
    #expect(agreement.setupTitle(in: english) == "Review What’s Sent to OpenAI")
    #expect(agreement.waitingText(in: vietnamese) == "Chờ bạn đồng ý dùng OpenAI")
  }

  /// A Template's sections go to OpenAI only where the Wearer lets it write
  /// (ADR-0012), and the reason they don't is the one the Wearer can act on.
  @Test func openAIWritesSectionsOnlyWhereTheSettingAndTheKeyAllowIt() throws {
    func block(_ writing: WritingSetting, key: Bool) throws -> SectionsBlock? {
      let selection = try Self.selection(
        transcription: .apple, writing: writing, openAIKey: key)
      let block = try selection.plans().sectionsBlock
      switch try? selection.engine().sections {
      case .success(let writer):
        #expect(writer.name == .openAI)
        #expect(block == nil)
      case .failure(let thrown): #expect(thrown == block)
      case nil: #expect(block != nil)
      }
      return block
    }

    #expect(try block(.automatic, key: true) == nil)
    #expect(try block(.openAI, key: true) == nil)
    #expect(try block(.automatic, key: false) == .engine(.openAIKeyNeeded))
    #expect(try block(.openAI, key: false) == .engine(.openAIKeyNeeded))
    #expect(try block(.apple, key: true) == .writingIsApple)
    #expect(try block(.apple, key: false) == .writingIsApple)
    #expect(try block(.transcriptOnly, key: true) == .writingIsOff)
    #expect(try block(.transcriptOnly, key: false) == .writingIsOff)
  }

  @Test func whatStopsATemplateSaysWhyAndOffersItsRemedy() {
    let english = Locale(identifier: "en_US")
    let key = SectionsBlock.engine(.openAIKeyNeeded)
    let agreement = SectionsBlock.engine(.openAIAgreementNeeded)
    let setting = SectionsBlock.writingIsApple

    #expect(key.reason(in: english) == "Writing with a Template needs your OpenAI key.")
    #expect(agreement.reason(in: english) == "What’s sent to OpenAI has changed.")
    #expect(
      setting.reason(in: english)
        == "Writing with a Template needs OpenAI. Set Writing to Automatic or OpenAI.")
    #expect([key, agreement, setting].map(\.remedy) == [.addKey, .review, .openSettings])
  }

  @Test func agreeingNeedsASavedKey() throws {
    let setup = OpenAISetup(keyStore: InMemoryKeyStore())

    #expect(throws: OpenAISetup.SetupError.noKey) {
      try setup.agree(to: OpenAIDisclosure.current())
    }
    #expect(try !setup.needsAgreement())
    #expect(try !setup.isReady())
  }

  @Test func thePlanFollowsTheDeviceAndTheSettingAsTheyChange() throws {
    let state = Changeable(AppleIntelligence.unavailable(.modelNotReady))
    let setting = Changeable(EngineSettings())
    let selection = EngineSelection(
      openAI: OpenAISetup(keyStore: InMemoryKeyStore()), settings: { setting.current },
      apple: { AppleCapabilities(transcription: true, writing: state.current) })

    #expect(throws: EngineSelection.Block.openAIKeyNeeded) { try selection.engine() }
    state.current = .available
    #expect(try Self.names(selection.engine()) == [[.apple], [.apple]])
    setting.current = EngineSettings(transcription: .openAI)
    #expect(try selection.plans().block == .openAIKeyNeeded)
  }

  @Test func onDeviceTranscriptionHearsTheSpokenLanguageTheWearerChose() throws {
    let heard = Changeable<[SpokenLanguage]>([])
    let selection = try Self.selection(
      transcription: .apple, openAIKey: true, spokenLanguage: .vietnamese, heard: heard)

    #expect(try Self.names(selection.engine()) == [[.apple], [.apple, .openAI]])
    #expect(heard.current == [.vietnamese])
  }

  @Test func theSettingIsStoredAndAutomaticUntilChosen() throws {
    let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
    #expect(EngineSettings.stored(in: defaults) == EngineSettings())
    let chosen = EngineSettings(
      transcription: .openAI, writing: .apple, spokenLanguage: .vietnamese)
    try chosen.store(in: defaults)
    #expect(EngineSettings.stored(in: defaults) == chosen)
  }

  @Test func theSpokenLanguageDefaultsFromThePreferredLanguagesUntilChosen() {
    #expect(EngineSettings().spokenLanguage == SpokenLanguage.preferred())
  }
}
