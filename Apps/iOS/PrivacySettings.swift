import NoteKit
import Observation

/// The Wearer's privacy choices. Changing the audio retention applies at once
/// to audio the iPhone already holds.
@MainActor @Observable
final class PrivacySettings {
  var retention: AudioRetention {
    didSet {
      guard retention != oldValue else { return }
      retention.store()
      let retentionChanged = retentionChanged
      Task { await retentionChanged() }
    }
  }

  @ObservationIgnored private let retentionChanged: @Sendable () async -> Void

  init(retentionChanged: @escaping @Sendable () async -> Void) {
    retention = AudioRetention.stored()
    self.retentionChanged = retentionChanged
  }
}
