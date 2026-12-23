import Foundation

/// What the iPhone's Live Activity shows about one Recording at a glance:
/// where it is and how long it has run. Content
/// stays out of it: the Lock Screen shows it to anyone holding the iPhone.
public struct RecordingGlance: Codable, Hashable, Sendable {
  public enum Phase: String, Codable, Hashable, Sendable {
    case recording
    /// The microphone is on, but its audio cannot be written.
    case notSaving
    case paused
    /// A call or Siri took the microphone; the Wearer resumes by hand.
    case interrupted
    /// The Recording ended and its Note is being made.
    case processing
  }

  public var phase: Phase
  /// While the microphone is on, where a running timer starts so that it
  /// shows recorded time: the start moved forward by every pause. Nil when
  /// no timer runs.
  public var timerStart: Date?
  /// The audio recorded up to the last pause.
  public var recordedMilliseconds: Int

  public init(phase: Phase, timerStart: Date? = nil, recordedMilliseconds: Int = 0) {
    self.phase = phase
    self.timerStart = timerStart
    self.recordedMilliseconds = recordedMilliseconds
  }
}
