import DestinationKit
import Foundation
import NoteKit
import Observation
import TransferKit
import UserNotifications

/// The Wearer's Double Tap choices. Each change is kept here, sent to the
/// Watch, and, for the notification choice, applied to the buttons under the
/// "Note ready" notification.
@MainActor @Observable
final class DoubleTapSettingsModel {
  var settings: DoubleTapSettings {
    didSet {
      guard settings != oldValue else { return }
      settings.store()
      sendToWatch()
      registerNotificationButtons()
    }
  }

  @ObservationIgnored private let outbox: WatchOutbox

  /// The Destinations the "Note ready" notification offers a button for.
  static let deliverButtons = [
    NoteReadyNotification.DeliverButton(
      destination: .reminders, title: String(localized: "Add to Reminders"))
  ]

  /// What the Wearer can choose for Double Tap on that notification.
  static let noteReadyChoices: [NoteReadyDoubleTap] =
    [.openNote] + deliverButtons.map { .deliver($0.destination) } + [.off]

  init(outbox: WatchOutbox) {
    self.outbox = outbox
    settings = .stored()
    registerNotificationButtons()
  }

  /// Sends the settings to the Watch: after every change, and whenever the
  /// session can reach a Watch app, such as just after it was installed.
  func sendToWatch() {
    outbox.send(settings)
  }

  private func registerNotificationButtons() {
    UNUserNotificationCenter.current().setNotificationCategories([
      NoteReadyNotification.category(for: settings.noteReady, offering: Self.deliverButtons)
    ])
  }
}
