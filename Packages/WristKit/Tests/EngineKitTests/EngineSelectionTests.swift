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
    transcription: StageSetting = .automatic, writing: StageSetting = .automatic,
    onDeviceTranscription: Bool = true, appleIntelligence: AppleIntelligence = .available,
    openAIKey: Bool = false
  ) throws -> EngineSelection {
    let setup = OpenAISetup(keyStore: InMemoryKeyStore())
    if openAIKey { try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key") }
    return EngineSelection(
      openAI: setup,
      settings: { EngineSettings(transcription: transcription, writing: writing) },
      apple: {
        AppleCapabilities(transcription: onDeviceTranscription, writing: appleIntelligence)
      },
      appleEngine: {
        AppleEngine(
          transcriber: ScriptedTranscriber(speech: [:]), model: ScriptedLanguageModel([]),
          spokenLanguage: .english)
      })
  }

  private static func names(_ engine: StagedEngine?) -> [[EngineName]]? {
    engine.map { [$0.transcription.map(\.name), $0.writing.map(\.name)] }
  }

  @Test func automaticRunsBothStagesOnTheIPhoneWithoutAKey() throws {
    let selection = try Self.selection()

    #expect(try Self.names(selection.engine()) == [[.apple], [.apple]])
  }

  @Test func automaticWithAKeyFallsBackToOpenAIForEachStage() throws {
    let selection = try Self.selection(openAIKey: true)

    #expect(try Self.names(selection.engine()) == [[.apple, .openAI], [.apple, .openAI]])
  }

  @Test(arguments: reasons)
  func automaticWritesWithOpenAIWhenAppleIntelligenceCannot(_ reason: AppleIntelligence.Reason)
    throws
  {
    let withKey = try Self.selection(appleIntelligence: .unavailable(reason), openAIKey: true)
    let withoutKey = try Self.selection(appleIntelligence: .unavailable(reason))

    #expect(try Self.names(withKey.engine()) == [[.apple, .openAI], [.openAI]])
    #expect(try withoutKey.engine() == nil)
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
    #expect(
      try Self.selection(writing: .apple, appleIntelligence: .unavailable(.modelNotReady))
        .engine() == nil)
  }

  @Test func openAINeedsTheKey() throws {
    #expect(try Self.selection(transcription: .openAI).plans().block == .openAIKeyNeeded)
    #expect(try Self.selection(writing: .openAI).engine() == nil)
  }

  @Test func thePlanFollowsTheDeviceAndTheSettingAsTheyChange() throws {
    let state = Changeable(AppleIntelligence.unavailable(.modelNotReady))
    let setting = Changeable(EngineSettings())
    let selection = EngineSelection(
      openAI: OpenAISetup(keyStore: InMemoryKeyStore()), settings: { setting.current },
      apple: { AppleCapabilities(transcription: true, writing: state.current) })

    #expect(try selection.engine() == nil)
    state.current = .available
    #expect(try Self.names(selection.engine()) == [[.apple], [.apple]])
    setting.current = EngineSettings(transcription: .openAI)
    #expect(try selection.plans().block == .openAIKeyNeeded)
  }

  @Test func theSettingIsStoredAndAutomaticUntilChosen() throws {
    let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
    #expect(EngineSettings.stored(in: defaults) == EngineSettings())
    try EngineSettings(transcription: .openAI, writing: .apple).store(in: defaults)
    #expect(
      EngineSettings.stored(in: defaults) == EngineSettings(transcription: .openAI, writing: .apple)
    )
  }
}
