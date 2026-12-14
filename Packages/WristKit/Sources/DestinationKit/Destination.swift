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
  /// When the Note's Recording was made.
  public let recordedAt: Date
  public let title: String
  public let oneLiner: String
  public let mode: Mode
  public let items: [ItemContent]
  /// Where each Item's Evidence can be replayed from, while the Recording
  /// audio exists.
  public let evidence: DeliveredEvidence?

  public init(
    noteID: UUID,
    recordedAt: Date,
    title: String,
    oneLiner: String,
    mode: Mode,
    items: [ItemContent],
    evidence: DeliveredEvidence? = nil
  ) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.items = items
    self.evidence = evidence
  }
}

/// The Recording audio of a delivered Note and the stretch of it that
/// replays each Item's Evidence, by the Item's index in `Delivery.items`.
public struct DeliveredEvidence: Hashable, Sendable {
  public let audio: URL
  public let replays: [Int: EvidenceReplay]

  public init(audio: URL, replays: [Int: EvidenceReplay]) {
    self.audio = audio
    self.replays = replays
  }
}

public enum DeliveryStatus: Hashable, Sendable {
  case delivered
  case failed
}
