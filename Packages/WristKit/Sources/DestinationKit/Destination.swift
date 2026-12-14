import Foundation
import NoteKit

/// A place outside WristNote that a Note, or some of its Items, is delivered
/// to (ADR-0004). Each Destination is one adapter behind this protocol.
public protocol Destination: Sendable {
  var id: DestinationID { get }
  func deliver(_ delivery: Delivery) async -> DeliveryStatus
}

/// A Note, or selected Items of it, handed to a Destination.
public struct Delivery: Hashable, Sendable {
  public let noteID: UUID
  public let title: String
  public let oneLiner: String
  public let mode: Mode
  public let items: [ItemContent]

  public init(noteID: UUID, title: String, oneLiner: String, mode: Mode, items: [ItemContent]) {
    self.noteID = noteID
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.items = items
  }
}

public enum DeliveryStatus: Hashable, Sendable {
  case delivered
  case failed
}
