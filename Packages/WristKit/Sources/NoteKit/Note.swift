import Foundation
import SwiftData

/// What the Wearer gets back from exactly one Recording. CloudKit-compatible
/// (ADR-0005): every attribute has a default, no unique constraints, and every
/// relationship is optional with an inverse.
@Model
public final class Note {
  /// The Note ID every Chunk of its Recording carries.
  public var id = UUID()
  /// When the Wearer started the Recording, on the Watch's clock. Notes are
  /// dated, ordered and grouped by it, and spoken dates resolve against it.
  public var recordedAt = Date.now
  public var statusName = NoteStatus.syncing.rawValue
  /// When the newest Chunk of the Recording reached the pipeline, on the
  /// iPhone's clock; a syncing Note waits a bounded time from here.
  public var lastChunkAt: Date?
  public var isPartial = false
  /// The Recording gave notice that it was recording: the meeting start sound
  /// played before capture began.
  public var noticeGiven = false
  public var modeName = Mode.auto.rawValue
  /// Where the Recording was made: the Watch, the iPhone or an imported file.
  public var sourceName = RecordingSource.watch.rawValue
  public var title = ""
  public var oneLiner = ""
  /// The sections the Note's Template asked the summary for, in its order;
  /// empty for a Note written with Default.
  public var sections: [NoteSection] = []
  /// The Template the Note was written with, as it was then (ADR-0012); nil
  /// until the Note is written.
  public var appliedTemplate: AppliedTemplate?
  public var segments: [Segment] = []
  /// One entry per Mark with speech around it, in the order the Marks were
  /// placed.
  public var flaggedMarks: [FlaggedMark] = []
  public var deliveries: [DeliveryRecord] = []
  /// Whether some Destination did not get the Note, so those Notes can be
  /// fetched; `record(_:)` and `forgetFailedDeliveries()` keep it.
  public var hasFailedDelivery = false
  /// Whether a ready Note has still to reach the Watch, the Wearer's
  /// notifications and its automatic Destinations; the next launch finishes
  /// what the app was killed in. Its audio is kept until then.
  public var isDeliveryPending = false
  /// When the Engine finished this Note; nil until then. The audio retention
  /// period and the usage month both count from here.
  public var processedAt: Date?
  /// What the Engine consumed to make this Note.
  public var usage = Usage.none
  /// Where each stage of making the Note ran; `nil` until it is made.
  public var stages: NoteStages?
  /// Why the last attempt to make the Note failed, or, on a ready one, the
  /// attempt to write its sections (`lacksSections`); else `nil`.
  public var problem: NoteProblem?
  /// How many times the Engine has failed to make this Note since it was
  /// last queued or retried.
  public var failedAttempts = 0
  /// When a Note queued for a network failure is tried again; nil when it is
  /// not waiting on a clock.
  public var retryAt: Date?
  /// Whether a queued Note waits because the Engine could not reach the
  /// network, so it is tried again as soon as the network returns rather
  /// than when `retryAt` comes.
  public var waitsForNetwork = false
  /// Whether the Wearer was notified that this Note waits or failed, so it
  /// is said once, not on every attempt; cleared when the Note is ready.
  public var notifiedWaiting = false
  /// The calendar event the Recording overlapped; nil when it overlapped none
  /// or the Wearer does not share a calendar.
  public var calendarEvent: CalendarContext?

  /// The Series of the recurring event this Note was recorded in; nil for any
  /// other Note.
  @Relationship(inverse: \Series.notes)
  public var series: Series?

  @Relationship(deleteRule: .cascade, inverse: \Recording.note)
  public var recording: Recording?

  @Relationship(deleteRule: .cascade, inverse: \Item.note)
  public var items: [Item]? = []

  public init(id: UUID, recordedAt: Date = .now) {
    self.id = id
    self.recordedAt = recordedAt
  }

  public var status: NoteStatus {
    get { NoteStatus(rawValue: statusName) ?? .failed }
    set { statusName = newValue.rawValue }
  }

  public var mode: Mode {
    get { Mode(rawValue: modeName) ?? .auto }
    set { modeName = newValue.rawValue }
  }

  public var source: RecordingSource {
    get { RecordingSource(rawValue: sourceName) ?? .watch }
    set { sourceName = newValue.rawValue }
  }

  /// The Note's Items in the order the Engine drafted them.
  public var orderedItems: [Item] {
    (items ?? []).sorted { $0.position < $1.position }
  }

  /// The to-do kinds Add to Reminders selects for this Note, and the ones
  /// that go there automatically: its Template's, Commitments and Tasks by
  /// default (ADR-0013).
  public var toDoKinds: Set<ItemKind> {
    appliedTemplate?.toDoKinds ?? ItemKind.defaultToDoKinds
  }

  /// A Note made from a Recording in which nothing was heard: ready, with no
  /// Items and no words in its transcript. It is listed as "No Speech Heard",
  /// and its audio is kept until the Wearer deletes it, whatever the audio
  /// retention, since a transcriber that wrongly heard nothing must not cost
  /// the Recording.
  public var heardNothing: Bool {
    status == .ready && orderedItems.isEmpty && !segments.hasWords
  }

  /// Whether nothing wrote the Note though words were heard: Writing was set
  /// to Transcript Only, so it has no one-liner and no Items, and its title
  /// is its event's or its first words.
  public var isUnwritten: Bool {
    status == .ready && segments.hasWords && stages.map { $0.writing == nil } == true
  }

  /// Whether the transcript is all the Note has: nothing wrote it, nor any
  /// sections since.
  public var isTranscriptOnly: Bool { isUnwritten && sections.isEmpty }

  /// Whether the Note was made without the sections its Template asks for:
  /// only OpenAI writes them, and it could not when the Note was made
  /// (ADR-0012). Its screen says so. Never for a Note that is only its
  /// transcript, which the Wearer chose.
  public var lacksSections: Bool {
    status == .ready && sections.isEmpty && segments.hasWords && !isTranscriptOnly
      && appliedTemplate?.template.asksForSections == true
  }

  /// Whether Add to Reminders has `item` chosen when it opens: an open to-do
  /// of one of the Note's to-do kinds, not yet in Reminders. A to-do already
  /// done is offered, never chosen.
  public func choosesForReminders(_ item: Item) -> Bool {
    item.canBeAddedToReminders && !item.isDone && toDoKinds.contains(item.kind)
  }
}

/// One continuous capture session, on the Watch or the iPhone, or one
/// imported audio file, as the iPhone keeps it.
@Model
public final class Recording {
  public var modeName = Mode.auto.rawValue
  public var durationMilliseconds = 0
  /// The reassembled audio, relative to the app's audio directory.
  public var audioFileName = ""
  /// The Wearer's Marks, in milliseconds from the start of the audio.
  public var markMilliseconds: [Int] = []
  /// When the Wearer started recording, on the Watch's clock.
  public var startedAt = Date.now
  /// The sequences of the Chunks the audio was joined from; a Chunk outside
  /// them that arrives later makes the Note again, or a Note of its own once
  /// this audio is deleted.
  public var chunkSequences: [Int] = []
  /// Whether the final Chunk or one before it had not arrived when the audio
  /// was joined, so the rest may still come. A Recording the Watch cut short
  /// is not incomplete once all its Chunks are here.
  public var isIncomplete = false
  public var note: Note?

  /// False once audio retention has deleted the audio.
  public var hasAudio: Bool { !audioFileName.isEmpty }

  public init(
    mode: Mode, durationMilliseconds: Int, audioFileName: String, startedAt: Date = .now,
    markMilliseconds: [Int] = [], chunkSequences: [Int] = [], isIncomplete: Bool = false
  ) {
    self.startedAt = startedAt
    self.chunkSequences = chunkSequences
    self.isIncomplete = isIncomplete
    self.modeName = mode.rawValue
    self.durationMilliseconds = durationMilliseconds
    self.audioFileName = audioFileName
    self.markMilliseconds = markMilliseconds
  }

  public var mode: Mode {
    Mode(rawValue: modeName) ?? .auto
  }
}

/// One line of a Note, citing the Segments it came from.
@Model
public final class Item {
  public var position = 0
  public var kindName = ItemKind.keyPoint.rawValue
  public var text = ""
  /// A to-do's title; the Wearer may edit it before adding it to Reminders.
  public var title = ""
  public var details = ""
  public var wristText = ""
  public var owner = Owner.unknown
  public var due: Date?
  public var dueHasTime = false
  public var priorityName: String?
  public var confidence = 0.0
  public var evidence = Evidence(segmentIDs: [], timestampMilliseconds: 0)
  public var quote = ""
  /// The Wearer ticked this to-do off.
  public var isDone = false
  /// The Destinations this Item has reached, so it is never sent to one
  /// twice.
  public var deliveredTo: [DestinationID] = []
  public var note: Note?

  public init(position: Int, content: ItemContent) {
    self.position = position
    self.kindName = content.kind.rawValue
    self.text = content.text
    self.title = content.title
    self.details = content.details
    self.wristText = content.wristText
    self.owner = content.owner
    self.due = content.due
    self.dueHasTime = content.dueHasTime
    self.priorityName = content.priority?.rawValue
    self.confidence = content.confidence
    self.evidence = content.evidence
    self.quote = content.quote
    self.isDone = content.isDone
  }

  public var kind: ItemKind {
    ItemKind(rawValue: kindName) ?? .keyPoint
  }

  public var priority: ItemPriority? {
    get { priorityName.flatMap(ItemPriority.init(rawValue:)) }
    set { priorityName = newValue?.rawValue }
  }

  /// Whether this to-do is in Reminders already, so it is never added twice.
  public var isInReminders: Bool { deliveredTo.contains(.reminders) }

  /// A to-do not yet in Reminders, which Add to Reminders offers.
  public var canBeAddedToReminders: Bool { kind.isToDo && !isInReminders }

  public var content: ItemContent {
    ItemContent(
      kind: kind,
      text: text,
      title: title,
      details: details,
      wristText: wristText,
      owner: owner,
      due: due,
      dueHasTime: dueHasTime,
      priority: priority,
      confidence: confidence,
      evidence: evidence,
      quote: quote,
      isDone: isDone
    )
  }
}

/// Whether delivery of a Note to one Destination succeeded, and when one that
/// could not reach it is tried again.
public struct DeliveryRecord: Codable, Hashable, Sendable {
  public var destination: DestinationID
  public var succeeded: Bool
  /// How many times in a row the Destination could not be reached.
  public var failedAttempts: Int
  /// When the delivery is tried again by itself; nil when it is not.
  public var retryAt: Date?

  public init(
    destination: DestinationID, succeeded: Bool, failedAttempts: Int = 0, retryAt: Date? = nil
  ) {
    self.destination = destination
    self.succeeded = succeeded
    self.failedAttempts = failedAttempts
    self.retryAt = retryAt
  }
}

extension Note {
  /// Stores how the latest delivery to a Destination went, in place of the
  /// one before.
  public func record(_ delivery: DeliveryRecord) {
    deliveries.removeAll { $0.destination == delivery.destination }
    deliveries.append(delivery)
    hasFailedDelivery = deliveries.contains { !$0.succeeded }
  }

  /// Drops the deliveries that failed, for a Note that is delivered anew.
  public func forgetFailedDeliveries() {
    deliveries.removeAll { !$0.succeeded }
    hasFailedDelivery = false
  }
}

/// The SwiftData schema of everything the iPhone stores.
public enum NoteStore {
  public static let schema = Schema([
    Note.self, Recording.self, Item.self, Series.self, LearnedTerm.self, DeletedNote.self,
    QuestionUsage.self,
  ])
}
