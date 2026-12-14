import Foundation
import WidgetKit

/// Whether a Recording is open, shared through the app group so the
/// ToggleRecording Control can show it. The Watch app writes; the Control reads.
enum RecordingState {
  static let groupIdentifier = "group.com.canhta.wristnote"
  static let toggleControlKind = "com.canhta.wristnote.ToggleRecording"

  private static let key = "isRecording"
  private static var defaults: UserDefaults? { UserDefaults(suiteName: groupIdentifier) }

  static var isRecording: Bool {
    defaults?.bool(forKey: key) ?? false
  }

  /// Writes the state and, when it changed, asks the system to redraw the Control.
  static func setRecording(_ isRecording: Bool) {
    guard self.isRecording != isRecording else { return }
    defaults?.set(isRecording, forKey: key)
    ControlCenter.shared.reloadControls(ofKind: toggleControlKind)
  }
}
