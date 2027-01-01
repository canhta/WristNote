import Foundation
import NoteKit

/// A place outside WristNote that a Note, or some of its Items, is delivered
/// to (ADR-0004). Each Destination is one adapter behind this protocol.
public protocol Destination: Sendable {
  var id: DestinationID { get }
  /// What the Wearer calls this Destination when choosing one for a Rule.
  var title: String { get }
  /// Whether this Destination takes a Note's to-dos one by one, each once
  /// (ADR-0013), rather than the whole Note.
  var takesToDos: Bool { get }
  /// Whether the Wearer has given what this Destination needs to receive
  /// Notes, such as an address. A Rule is offered only these.
  var isSetUp: Bool { get }
  /// The Wearer's off switch: whether Notes go here without being asked.
  func isEnabled() async -> Bool
  func deliver(_ delivery: Delivery) async -> DeliveryStatus
}

extension Destination {
  public var takesToDos: Bool { false }
  public var isSetUp: Bool { true }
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
  /// Nothing was heard in the Recording (`Note.heardNothing`).
  public let heardNothing: Bool
  public let items: [ItemContent]
  /// The Wearer's flagged Marks. They are not Items: a Destination that takes
  /// only some kinds of Item is given none.
  public let flaggedMarks: [FlaggedMark]
  /// Where each Item's and flagged Mark's Evidence can be replayed from, while
  /// the Recording audio exists.
  public let evidence: DeliveredEvidence?
  /// What was said, a paragraph per Segment, in order.
  public let transcript: [String]
  /// Whether the transcript is all the Note has (`Note.isTranscriptOnly`).
  public let isTranscriptOnly: Bool

  public init(
    noteID: UUID,
    recordedAt: Date,
    title: String,
    oneLiner: String,
    mode: Mode,
    isPartial: Bool,
    heardNothing: Bool = false,
    items: [ItemContent],
    flaggedMarks: [FlaggedMark] = [],
    evidence: DeliveredEvidence? = nil,
    transcript: [String] = [],
    isTranscriptOnly: Bool = false
  ) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.isPartial = isPartial
    self.heardNothing = heardNothing
    self.items = items
    self.flaggedMarks = flaggedMarks
    self.evidence = evidence
    self.transcript = transcript
    self.isTranscriptOnly = isTranscriptOnly
  }
}

/// The Recording audio of a delivered Note and the stretch of it that
/// replays each Item's Evidence, by the Item's index in `Delivery.items`, and
/// each flagged Mark's, by `FlaggedMark.evidenceIndex`.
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
      func replay(of evidence: Evidence) -> EvidenceReplay? {
        EvidenceReplay(
          evidence: evidence, segments: note.segments,
          recordingMilliseconds: recording.durationMilliseconds)
      }
      for (index, item) in items.enumerated() {
        replays[index] = replay(of: item.evidence)
      }
      for (position, flag) in note.flaggedMarks.enumerated() {
        replays[FlaggedMark.evidenceIndex(at: position, itemCount: items.count)] = replay(
          of: flag.evidence)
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
      heardNothing: note.heardNothing,
      items: items,
      flaggedMarks: note.flaggedMarks,
      evidence: evidence,
      transcript: note.segments.sorted { $0.startMilliseconds < $1.startMilliseconds }
        .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty },
      isTranscriptOnly: note.isTranscriptOnly
    )
  }

  /// The same delivery holding only the given Items, without the transcript,
  /// flagged Marks or Evidence replays (they are by position in the whole
  /// Note).
  public func keeping(_ items: [ItemContent]) -> Delivery {
    Delivery(
      noteID: noteID, recordedAt: recordedAt, title: title, oneLiner: oneLiner, mode: mode,
      isPartial: isPartial, items: items)
  }
}

public enum DeliveryStatus: Hashable, Sendable {
  case delivered
  /// The Destination refused it, or cannot take it: trying again by itself
  /// would not help.
  case failed
  /// The Destination could not be reached or was too busy, so the delivery
  /// waits and is tried again.
  case unreachable
}

extension WatchNote {
  /// A ready Note as the Watch shows it.
  public init(_ delivery: Delivery) {
    self.init(
      noteID: delivery.noteID,
      recordedAt: delivery.recordedAt,
      title: delivery.title,
      oneLiner: delivery.oneLiner,
      mode: delivery.mode,
      isPartial: delivery.isPartial,
      heardNothing: delivery.heardNothing,
      items: delivery.items,
      flaggedMarks: delivery.flaggedMarks
    )
  }
}
