import Foundation
import NoteKit

/// A place outside WristNote that a Note, or some of its Items, is delivered
/// to (ADR-0004). Each Destination is one adapter behind this protocol.
public protocol Destination: Sendable {
  var id: DestinationID { get }
  /// What the Wearer calls this Destination when choosing one for a Rule.
  var title: String { get }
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
  /// Where each Item's Evidence can be replayed from, while the Recording
  /// audio exists.
  public let evidence: DeliveredEvidence?

  public init(
    noteID: UUID,
    recordedAt: Date,
    title: String,
    oneLiner: String,
    mode: Mode,
    isPartial: Bool,
    items: [ItemContent],
    evidence: DeliveredEvidence? = nil
  ) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.isPartial = isPartial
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

extension Delivery {
  /// A Note as its Destinations receive it. Given the folder its Recording
  /// audio is in, and while the audio exists, it carries each Item's Evidence
  /// replay too.
  public init(_ note: Note, audioDirectory: URL? = nil) {
    let items = note.orderedItems.map(\.content)
    var evidence: DeliveredEvidence?
    if let audioDirectory, let recording = note.recording, recording.hasAudio {
      var replays: [Int: EvidenceReplay] = [:]
      for (index, item) in items.enumerated() {
        replays[index] = EvidenceReplay(
          evidence: item.evidence, segments: note.segments,
          recordingMilliseconds: recording.durationMilliseconds)
      }
      evidence = DeliveredEvidence(
        audio: audioDirectory.appending(path: recording.audioFileName), replays: replays)
    }
    self.init(
      noteID: note.id,
      recordedAt: note.recordedAt,
      title: note.title,
      oneLiner: note.oneLiner,
      mode: note.mode,
      isPartial: note.isPartial,
      items: items,
      evidence: evidence
    )
  }

  /// The same delivery holding only the Items of the given kinds, without
  /// Evidence replays (they are by position in the whole Note).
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
