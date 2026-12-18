import Foundation
import Synchronization
import Testing
import WristKitTestSupport

@testable import EngineKit

@Suite struct EngineSelectionTests {
  private static func selection(
    _ appleIntelligence: AppleIntelligence, openAIKey: String? = nil
  ) throws -> EngineSelection {
    let setup = OpenAISetup(keyStore: InMemoryKeyStore())
    if let openAIKey { try setup.accept(OpenAIDisclosure.current(), key: openAIKey) }
    return EngineSelection(
      openAI: setup, appleIntelligence: { appleIntelligence },
      appleEngine: {
        AppleEngine(
          transcriber: ScriptedTranscriber(speech: [:]), model: ScriptedLanguageModel([]),
          spokenLanguage: .english)
      })
  }

  @Test func anAppleIntelligenceDeviceUsesTheAppleEngineWithoutAKey() throws {
    let selection = try Self.selection(.available)

    #expect(try selection.choice() == .apple)
    #expect(try selection.engine() is AppleEngine)
  }

  @Test func aWearerWhoOptedIntoOpenAIKeepsTheOpenAIEngineOnAnAppleIntelligenceDevice() throws {
    let selection = try Self.selection(.available, openAIKey: "sk-test-not-a-real-key")

    #expect(try selection.choice() == .openAI)
    #expect(try selection.engine() is OpenAIEngine)
  }

  @Test(arguments: [
    AppleIntelligence.Reason.deviceNotEligible,
    .appleIntelligenceNotEnabled,
    // Also what a device reports while Siri's language is one Apple
    // Intelligence cannot use with the device's, such as Vietnamese.
    .modelNotReady,
  ])
  func withoutAppleIntelligenceTheOpenAIEngineRunsOnceTheWearerGivesAKey(
    reason: AppleIntelligence.Reason
  ) throws {
    let withoutKey = try Self.selection(.unavailable(reason))
    #expect(try withoutKey.choice() == .openAIKeyNeeded(reason))
    #expect(try withoutKey.engine() == nil)

    let withKey = try Self.selection(.unavailable(reason), openAIKey: "sk-test-not-a-real-key")
    #expect(try withKey.choice() == .openAI)
    #expect(try withKey.engine() is OpenAIEngine)
  }

  @Test func theChoiceFollowsTheDeviceAsItChanges() throws {
    let state = LockedState(AppleIntelligence.unavailable(.modelNotReady))
    let selection = EngineSelection(
      openAI: OpenAISetup(keyStore: InMemoryKeyStore()), appleIntelligence: { state.value },
      appleEngine: {
        AppleEngine(
          transcriber: ScriptedTranscriber(speech: [:]), model: ScriptedLanguageModel([]),
          spokenLanguage: .english)
      })

    #expect(try selection.engine() == nil)
    state.value = .available
    #expect(try selection.engine() is AppleEngine)
  }

  @Test func removingTheKeyReturnsAnAppleIntelligenceDeviceToTheAppleEngine() throws {
    let keys = InMemoryKeyStore()
    let setup = OpenAISetup(keyStore: keys)
    try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key")
    let selection = EngineSelection(openAI: setup, appleIntelligence: { .available })

    #expect(try selection.choice() == .openAI)
    try setup.reset()
    #expect(try selection.choice() == .apple)
  }
}

/// A value a test changes while the code under test reads it.
final class LockedState<Value: Sendable>: Sendable {
  private let state: Mutex<Value>

  init(_ value: Value) { state = Mutex(value) }

  var value: Value {
    get { state.withLock { $0 } }
    set { state.withLock { $0 = newValue } }
  }
}
