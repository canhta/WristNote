import Foundation
import NoteKit

/// A place outside WristNote that a Note, or some of its Items, is delivered
/// to (ADR-0004). Each Destination is one adapter behind this protocol.
public protocol Destination: Sendable {
  var id: DestinationID { get }
  /// The kinds of Item this Destination takes; nil takes the whole Note.
  var itemKinds: Set<ItemKind>? { get }
  /// The Wearer's off switch: whether Notes go here without being asked.
  func isEnabled() async -> Bool
  func deliver(_ delivery: Delivery) async -> DeliveryStatus
}

extension Destination {
  public var itemKinds: Set<ItemKind>? { nil }
  public func isEnabled() async -> Bool { true }
}

/// A Note, or selected Items of it, handed to a Destination.
public struct Delivery: Hashable, Sendable {
  public let noteID: UUID
  /// When the Note's Recording was made.
  public let recordedAt: Date
  public let title: String
  public let oneLiner: String
  public let mode: Mode
  public let isPartial: Bool
  public let items: [ItemContent]

  public init(
    noteID: UUID,
    recordedAt: Date,
    title: String,
    oneLiner: String,
    mode: Mode,
    isPartial: Bool,
    items: [ItemContent]
  ) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.isPartial = isPartial
    self.items = items
  }
}

extension Delivery {
  /// A Note as its Destinations receive it.
  public init(_ note: Note) {
    self.init(
      noteID: note.id,
      recordedAt: note.createdAt,
      title: note.title,
      oneLiner: note.oneLiner,
      mode: note.mode,
      isPartial: note.isPartial,
      items: note.orderedItems.map(\.content)
    )
  }

  /// The same delivery holding only the Items of the given kinds.
  public func keeping(_ kinds: Set<ItemKind>) -> Delivery {
    Delivery(
      noteID: noteID, recordedAt: recordedAt, title: title, oneLiner: oneLiner, mode: mode,
      isPartial: isPartial, items: items.filter { kinds.contains($0.kind) })
  }
}

public enum DeliveryStatus: Hashable, Sendable {
  case delivered
  case failed
}
