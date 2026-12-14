import CaptureKit
import Synchronization

/// Remembers every alert the Recorder raises.
final class RecordedAlerts: RecordingAlerts {
  private let alerts = Mutex<[RecordingAlert]>([])

  var raised: [RecordingAlert] { alerts.withLock { $0 } }

  func raise(_ alert: RecordingAlert) {
    alerts.withLock { $0.append(alert) }
  }
}
