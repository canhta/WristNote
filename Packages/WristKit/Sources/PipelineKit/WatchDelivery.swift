import DestinationKit
import NoteKit

/// How the pipeline keeps the Watch up to date. The Watch is part of
/// WristNote, not a Destination (a place outside WristNote, GLOSSARY.md): every
/// Note goes to it, with no off switch, no Rule and no delivery record.
public protocol WatchDelivery: Sendable {
  /// Sends a ready Note to the Watch: what it shows, the Evidence clips it
  /// replays, and a notification that the Note is ready.
  func send(_ note: Delivery) async
  /// Tells the Watch where a Note that is not ready yet stands: a bare
  /// `WatchNote` with its status.
  func report(_ status: WatchNote)
  /// Tells the Watch whether a delivery the Wearer asked for there worked.
  func report(_ result: DeliveryResult)
}
