import Foundation

/// What the Wearer's Watch is showing, as far as Double Tap cares.
public enum RecordingActivity: Hashable, Sendable {
  case ready
  case recording
  /// Stopped, with the 3-second Undo still open.
  case undoing
  case paused
  case interrupted

  /// A Recording is open: recording, paused or interrupted.
  public var isRecordingOpen: Bool {
    switch self {
    case .recording, .paused, .interrupted: true
    case .ready, .undoing: false
    }
  }
}

/// A button on the Watch's recording screens that Double Tap can press.
public enum RecordingControl: Hashable, Sendable {
  case mark
  case pause
  case resume
  case stop
}

/// What Double Tap does while a Recording is open.
public enum RecordingDoubleTap: String, CaseIterable, Codable, Hashable, Sendable {
  case mark
  case stop
  case pauseResume
  case off

  /// The one control Double Tap presses on this screen; nil when it presses
  /// none. Stop is a target only while audio is being recorded, because only
  /// then does stopping open the 3-second Undo; a paused or interrupted
  /// Recording ends at once, so a Double Tap never ends it. Nothing is a
  /// target while the Undo window is open, so a second Double Tap cannot
  /// confirm the stop or undo it by accident.
  public func control(during activity: RecordingActivity) -> RecordingControl? {
    switch (self, activity) {
    case (.mark, .recording): .mark
    case (.stop, .recording): .stop
    case (.pauseResume, .recording): .pause
    case (.pauseResume, .paused), (.pauseResume, .interrupted): .resume
    default: nil
    }
  }

  /// Whether Double Tap may scroll the Watch's home screen. It may on the
  /// Record button, where it is not assigned to anything; once a Recording is
  /// open or being undone it presses its control or does nothing, so a stray
  /// gesture never scrolls the controls out of view.
  public func scrollsHome(during activity: RecordingActivity) -> Bool {
    activity == .ready || control(during: activity) != nil
  }
}

/// What Double Tap does on the notification that says a Note is ready.
/// Tapping the notification opens the Note, so there is no Open button to
/// press.
public enum NoteReadyDoubleTap: Codable, Hashable, Sendable {
  /// Delivers the Note to this Destination, named by identity (ADR-0004).
  case deliver(DestinationID)
  case off
}

/// What Double Tap does on a Note's pages.
public enum NoteDoubleTap: String, CaseIterable, Codable, Hashable, Sendable {
  case nextPage
  case off
}

/// The Wearer's Double Tap choices for each context. Set on the iPhone and
/// sent to the Watch.
public struct DoubleTapSettings: Codable, Hashable, Sendable {
  public var recording: RecordingDoubleTap
  public var noteReady: NoteReadyDoubleTap
  public var noteDetail: NoteDoubleTap

  public static let standard = DoubleTapSettings(
    recording: .mark, noteReady: .deliver(.reminders), noteDetail: .nextPage)
  public static let defaultsKey = "doubleTapSettings"

  public init(
    recording: RecordingDoubleTap, noteReady: NoteReadyDoubleTap, noteDetail: NoteDoubleTap
  ) {
    self.recording = recording
    self.noteReady = noteReady
    self.noteDetail = noteDetail
  }

  /// The Wearer's choices, or the standard ones before they make any.
  public static func stored(in defaults: UserDefaults = .standard) -> DoubleTapSettings {
    defaults.data(forKey: defaultsKey)
      .flatMap { try? JSONDecoder().decode(DoubleTapSettings.self, from: $0) } ?? .standard
  }

  public func store(in defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey)
  }
}
