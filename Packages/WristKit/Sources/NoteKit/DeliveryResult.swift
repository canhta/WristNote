import Foundation

/// What the iPhone tells the Watch after the Wearer asked, on the Watch, for
/// a Note to go to a Destination: whether it got there.
public struct DeliveryResult: Codable, Hashable, Sendable {
  public var noteID: UUID
  public var destination: DestinationID
  public var succeeded: Bool

  public init(noteID: UUID, destination: DestinationID, succeeded: Bool) {
    self.noteID = noteID
    self.destination = destination
    self.succeeded = succeeded
  }
}
