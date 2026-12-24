import EngineKit
import Foundation

/// Tells the voices in a Recording apart, on the device (ADR-0014). It knows
/// voices, not people: which one is the Wearer is read from the words.
public protocol SpeakerFinder: Sendable {
  /// The turns in `audio`, in order; none when it holds one voice.
  func turns(in audio: URL) async throws -> [SpeakerTurn]
}
