import Foundation
import FoundationModels
import Speech

/// Whether this device can run the Apple Engine: Apple Intelligence's
/// on-device model is ready and the device transcribes speech on device.
public enum AppleIntelligence: Hashable, Sendable {
  case available
  case unavailable(Reason)

  /// `SystemLanguageModel.Availability.UnavailableReason`
  /// (developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum/unavailablereason).
  public enum Reason: Hashable, Sendable {
    /// The device does not support Apple Intelligence, or cannot transcribe
    /// on device.
    case deviceNotEligible
    /// The Wearer turned Apple Intelligence off.
    case appleIntelligenceNotEnabled
    /// The model is not ready: still downloading, or Apple Intelligence is
    /// waiting on a setting such as Siri's language matching the device's.
    case modelNotReady
  }

  /// This device's state, from `SystemLanguageModel.default.availability`
  /// and `SpeechTranscriber.isAvailable`.
  public static func current() -> AppleIntelligence {
    guard SpeechTranscriber.isAvailable else { return .unavailable(.deviceNotEligible) }
    switch SystemLanguageModel.default.availability {
    case .available: return .available
    case .unavailable(.deviceNotEligible): return .unavailable(.deviceNotEligible)
    case .unavailable(.appleIntelligenceNotEnabled):
      return .unavailable(.appleIntelligenceNotEnabled)
    case .unavailable: return .unavailable(.modelNotReady)
    }
  }
}

/// Which Engine writes the Wearer's Notes (ADR-0001): the OpenAI Engine once
/// the Wearer has opted into it by accepting its disclosure and saving a
/// key; otherwise the Apple Engine when Apple Intelligence is available;
/// otherwise none, until the Wearer gives an OpenAI key.
public struct EngineSelection: Sendable {
  public enum Choice: Hashable, Sendable {
    case apple
    case openAI
    /// Neither Engine can run: the app asks for an OpenAI key. `reason` is
    /// why the Apple Engine cannot.
    case openAIKeyNeeded(AppleIntelligence.Reason)
  }

  private let openAI: OpenAISetup
  private let appleIntelligence: @Sendable () -> AppleIntelligence
  private let appleEngine: @Sendable () -> any Engine

  public init(
    openAI: OpenAISetup,
    appleIntelligence: @escaping @Sendable () -> AppleIntelligence = { .current() },
    appleEngine: @escaping @Sendable () -> any Engine = { AppleEngine() }
  ) {
    self.openAI = openAI
    self.appleIntelligence = appleIntelligence
    self.appleEngine = appleEngine
  }

  public func choice() throws -> Choice {
    if try openAI.isReady() { return .openAI }
    switch appleIntelligence() {
    case .available: return .apple
    case .unavailable(let reason): return .openAIKeyNeeded(reason)
    }
  }

  /// The chosen Engine, or nil while the app waits for an OpenAI key.
  public func engine() throws -> (any Engine)? {
    switch try choice() {
    case .openAI: try openAI.engine()
    case .apple: appleEngine()
    case .openAIKeyNeeded: nil
    }
  }
}
