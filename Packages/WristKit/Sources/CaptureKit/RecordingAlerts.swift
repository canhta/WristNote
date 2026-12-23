import Foundation

/// Something the Recorder wants the Wearer to know without looking at the
/// Watch: the app answers each with a haptic and, where needed, a local
/// notification.
public enum RecordingAlert: Hashable, Sendable {
  /// A call or Siri took the microphone. The Wearer must resume by hand,
  /// because a Recording cannot restart in the background.
  case interrupted(noteID: UUID)
  case resumed(noteID: UUID)
  /// The audio cannot be written, as when storage is full, so nothing is
  /// being recorded. The Recorder keeps trying.
  case notSaving(noteID: UUID)
  /// The audio is written again, in the same Recording.
  case savingAgain(noteID: UUID)
  /// The Recording ended without audio that could not be written: it became a
  /// partial Note.
  case endedMissingAudio(noteID: UUID)
  /// The interruption was not resumed in time: what was captured became a partial Note.
  case endedPartial(noteID: UUID)
  /// The battery was critically low, so the Recording finished by itself.
  case endedOnLowBattery(noteID: UUID)
  /// The Recording ended with audio this device has no room to finish saving.
  /// It is kept, and the Recorder keeps trying.
  case waitingToSave(noteID: UUID)
  /// What waited is saved, whole or as a partial Note.
  case savedAfterWaiting(noteID: UUID, isPartial: Bool)
}

public protocol RecordingAlerts: Sendable {
  func raise(_ alert: RecordingAlert)
}
