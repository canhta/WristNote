import Foundation

/// Something the Recorder wants the Wearer to know without looking at the
/// Watch: the app answers each with a haptic and, where needed, a local
/// notification.
public enum RecordingAlert: Hashable, Sendable {
  /// A call or Siri took the microphone. The Wearer must resume by hand,
  /// because a Recording cannot restart in the background.
  case interrupted(noteID: UUID)
  case resumed(noteID: UUID)
  /// The interruption was not resumed in time: what was captured became a partial Note.
  case endedPartial(noteID: UUID)
  /// The battery was critically low, so the Recording finished by itself.
  case endedOnLowBattery(noteID: UUID)
}

public protocol RecordingAlerts: Sendable {
  func raise(_ alert: RecordingAlert)
}
