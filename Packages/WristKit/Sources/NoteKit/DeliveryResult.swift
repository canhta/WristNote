import Foundation

/// What the iPhone tells the Watch after the Wearer asked, on the Watch, for
/// a Note to go to a Destination: how it went.
public struct DeliveryResult: Codable, Hashable, Sendable {
  public var noteID: UUID
  public var destination: DestinationID
  public var outcome: DeliveryOutcome

  public init(noteID: UUID, destination: DestinationID, outcome: DeliveryOutcome) {
    self.noteID = noteID
    self.destination = destination
    self.outcome = outcome
  }
}

/// How a delivery the Wearer asked for went.
public enum DeliveryOutcome: String, Codable, Hashable, Sendable {
  /// The Note is at the Destination.
  case delivered
  /// The Note holds nothing the Destination takes, such as no Commitments
  /// for Reminders, so there was nothing to deliver.
  case nothingToAdd
  /// The Note did not get there.
  case failed
}
