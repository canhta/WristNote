import DestinationKit
import Foundation

/// Where the pipeline posts what it tells the Wearer about a Note when they
/// may not be looking: the notification center on the iPhone, a fake in
/// tests.
public protocol NoteNotifier: Sendable {
  /// Posts a notification, replacing one with the same identifier.
  func post(_ notification: NoteNotificationContent) async
  /// Removes notifications already shown or still waiting to be.
  func remove(_ identifiers: [String]) async
}
