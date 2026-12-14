import WatchKit

/// What the Wearer feels when something happens to a Recording they may not
/// be looking at. Each has its own pattern, so the four can be told apart by
/// touch alone.
enum RecordingHaptic {
  case start
  case stop
  case mark
  case pause
  case interruption

  private var type: WKHapticType {
    switch self {
    case .start: .start
    case .stop: .stop
    case .mark: .success
    case .pause: .click
    case .interruption: .failure
    }
  }

  func play() {
    WKInterfaceDevice.current().play(type)
  }
}
