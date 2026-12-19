import Foundation

/// What the iPhone's Live Activity shows about one Recording at a glance:
/// where it is, how long it has run, and when its audio last arrived. Content
/// stays out of it: the Lock Screen shows it to anyone holding the iPhone.
public struct RecordingGlance: Codable, Hashable, Sendable {
  public enum Phase: String, Codable, Hashable, Sendable {
    case recording
    case paused
    /// A call or Siri took the microphone; the Wearer resumes by hand.
    case interrupted
    /// The Recording ended and its Note is being made.
    case processing
    /// The Note waits for Transcription and Writing to be set up, or for the network.
    case waiting
    case ready
    case failed
  }

  public var phase: Phase
  /// While the microphone is on, where a running timer starts so that it
  /// shows recorded time: the start moved forward by every pause. Nil when
  /// no timer runs.
  public var timerStart: Date?
  /// The audio recorded so far: on the iPhone, up to the last pause; for a
  /// Watch Recording, what has reached the iPhone.
  public var recordedMilliseconds: Int
  /// When the newest audio of a Watch Recording reached the iPhone.
  public var lastAudioAt: Date?

  public init(
    phase: Phase, timerStart: Date? = nil, recordedMilliseconds: Int = 0, lastAudioAt: Date? = nil
  ) {
    self.phase = phase
    self.timerStart = timerStart
    self.recordedMilliseconds = recordedMilliseconds
    self.lastAudioAt = lastAudioAt
  }

  /// The Recording is over: its Note is made or has failed.
  public var isOver: Bool { phase == .ready || phase == .failed }
}
