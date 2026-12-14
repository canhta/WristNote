import NoteKit
import Observation

/// The Wearer's Double Tap choices on this Watch: the last ones the iPhone
/// sent, or the standard ones before any arrive.
@MainActor @Observable
final class DoubleTapPreferences {
  private(set) var settings: DoubleTapSettings

  init() {
    settings = .stored()
  }

  func apply(_ settings: DoubleTapSettings) {
    guard settings != self.settings else { return }
    self.settings = settings
    settings.store()
  }
}
