import WatchKit

/// What the Wearer feels when something happens to a Recording they may not
/// be looking at. Each has its own pattern, so they can be told apart by
/// touch alone, and each pattern keeps the meaning the HIG gives it: an
/// interruption is Retry, "an action failed but they can retry it".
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
    case .interruption: .retry
    }
  }

  func play() {
    WKInterfaceDevice.current().play(type)
  }
}
