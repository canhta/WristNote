import os

extension Logger {
  /// The one subsystem every WristNote log line is filed under.
  public static let wristNoteSubsystem = "com.canhta.wristnote"

  /// A logger for one part of WristNote. Log IDs, durations and usage only:
  /// transcript, audio and Note content stay out of logs.
  public init(category: String) {
    self.init(subsystem: Self.wristNoteSubsystem, category: category)
  }
}
