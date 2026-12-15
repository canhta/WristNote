import Foundation
import NoteKit
import UserNotifications

/// The notification that says a Note is ready, and the buttons under it. On
/// Apple Watch, Double Tap presses the first button that is not destructive,
/// so the Wearer's choice for Double Tap on that notification is the order of
/// the buttons, and Off is no buttons at all.
public enum NoteReadyNotification {
  public static let categoryIdentifier = "noteReady"
  public static let openActionIdentifier = "openNote"
  private static let deliverActionPrefix = "deliver."

  /// A button that delivers the Note to one Destination, such as "Add to
  /// Reminders".
  public struct DeliverButton: Hashable, Sendable {
    public let destination: DestinationID
    public let title: String

    public init(destination: DestinationID, title: String) {
      self.destination = destination
      self.title = title
    }
  }

  /// The action identifier of the button that delivers to a Destination.
  public static func deliverActionIdentifier(_ destination: DestinationID) -> String {
    deliverActionPrefix + destination.rawValue
  }

  /// The Destination a pressed button delivers to; nil for any other button.
  public static func destination(ofAction identifier: String) -> DestinationID? {
    guard identifier.hasPrefix(deliverActionPrefix) else { return nil }
    let name = identifier.dropFirst(deliverActionPrefix.count)
    return name.isEmpty ? nil : DestinationID(String(name))
  }

  /// The category to register with the notification center. Open runs in the
  /// foreground, on the device where the Wearer pressed it, which on a Watch
  /// is the Watch app; a deliver button runs in the background on the iPhone,
  /// where the Destinations live. The button Double Tap should press comes
  /// first: the chosen Destination's, or Open.
  public static func category(
    for choice: NoteReadyDoubleTap, offering buttons: [DeliverButton], locale: Locale = .current
  ) -> UNNotificationCategory {
    let open = UNNotificationAction(
      identifier: openActionIdentifier,
      title: localized("Open Note", table: "Destinations", in: locale), options: [.foreground])
    let deliver = buttons.map {
      UNNotificationAction(
        identifier: deliverActionIdentifier($0.destination), title: $0.title, options: [])
    }
    let actions: [UNNotificationAction]
    switch choice {
    case .off:
      actions = []
    case .deliver(let destination):
      let chosen = deliver.filter { $0.identifier == deliverActionIdentifier(destination) }
      let others = deliver.filter { $0.identifier != deliverActionIdentifier(destination) }
      actions = chosen + [open] + others
    case .openNote:
      actions = [open] + deliver
    }
    return UNNotificationCategory(
      identifier: categoryIdentifier, actions: actions, intentIdentifiers: [], options: [])
  }
}
