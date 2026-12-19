import Foundation
import NoteKit
import SwiftData
import Testing

@testable import DestinationKit

/// What a Destination and the Watch are given of a Note's flagged Marks.
@Suite struct FlaggedMarkDeliveryTests {
  static let audioDirectory = URL(filePath: "/audio")

  static let keyPoint = ItemContent(
    kind: .keyPoint, text: "Launch moves to May.", wristText: "Launch moves to May",
    owner: .unknown, due: nil, confidence: 0.9,
    evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 5_000))

  static let flags = [
    FlaggedMark(
      summary: "Pricing was the open question.",
      evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 10_000)),
    FlaggedMark(
      summary: "Budget is frozen.",
      evidence: Evidence(segmentIDs: [1], timestampMilliseconds: 215_000)),
  ]

  let container: ModelContainer

  init() throws {
    container = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
  }

  /// A stored Note of a 4-minute Recording with one Item and two flagged Marks.
  @MainActor func note(hasAudio: Bool = true) throws -> Note {
    let note = Note(id: UUID(), recordedAt: Date(timeIntervalSince1970: 1_797_235_200))
    note.title = "Standup"
    note.oneLiner = "One line."
    note.mode = .meeting
    note.segments = [
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 20_000, text: "a"),
      Segment(id: 1, startMilliseconds: 200_000, durationMilliseconds: 20_000, text: "b"),
    ]
    note.items = [Item(position: 0, content: Self.keyPoint)]
    note.flaggedMarks = Self.flags
    note.recording = Recording(
      mode: .meeting, durationMilliseconds: 220_000, audioFileName: hasAudio ? "r.m4a" : "")
    container.mainContext.insert(note)
    return note
  }

  @Test @MainActor func aDeliveryCarriesTheNotesFlaggedMarks() throws {
    let delivery = Delivery(try note())

    #expect(delivery.flaggedMarks == Self.flags)
    #expect(delivery.items == [Self.keyPoint])
  }

  @Test @MainActor func eachFlaggedMarkReplaysAfterTheItemsInTheDeliveredEvidence() throws {
    let note = try note()
    let delivery = Delivery(note, audioDirectory: Self.audioDirectory)

    let evidence = try #require(delivery.evidence)
    #expect(evidence.audio == Self.audioDirectory.appending(path: "r.m4a"))
    #expect(Set(evidence.replays.keys) == [0, 1, 2])
    for (position, flag) in Self.flags.enumerated() {
      let expected = EvidenceReplay(
        evidence: flag.evidence, segments: note.segments, recordingMilliseconds: 220_000)
      #expect(evidence.replays[FlaggedMark.evidenceIndex(at: position, itemCount: 1)] == expected)
    }
  }

  @Test @MainActor func aDestinationThatTakesOnlySomeItemsGetsNoFlaggedMarks() throws {
    let delivery = Delivery(try note(), audioDirectory: Self.audioDirectory)

    let kept = delivery.keeping([Self.keyPoint])

    #expect(kept.items == [Self.keyPoint])
    #expect(kept.flaggedMarks.isEmpty)
    #expect(kept.evidence == nil)
  }

  @Test @MainActor func theWatchIsToldTheFlaggedMarksOfTheNote() throws {
    let delivery = Delivery(try note())

    let watchNote = WatchNote(delivery)

    #expect(watchNote.noteID == delivery.noteID)
    #expect(watchNote.title == "Standup")
    #expect(watchNote.items == [Self.keyPoint])
    #expect(watchNote.flaggedMarks == Self.flags)
    #expect(watchNote.status == .ready)
  }

  @Test @MainActor func theEvidenceIndexOfAFlaggedMarkFollowsTheItems() {
    #expect(FlaggedMark.evidenceIndex(at: 0, itemCount: 3) == 3)
    #expect(FlaggedMark.evidenceIndex(at: 2, itemCount: 0) == 2)
  }

  @Test @MainActor func aShortcutsNoteCarriesTheFlaggedMarksInItsText() async throws {
    let stored = Note(id: UUID(), recordedAt: .now)
    stored.status = .ready
    stored.flaggedMarks = Self.flags
    container.mainContext.insert(stored)
    try container.mainContext.save()

    let latest = try #require(try await ShortcutsNotes(modelContainer: container).latest())

    #expect(latest.flaggedMarks == Self.flags)
    #expect(latest.text.contains("Flagged\n• Pricing was the open question."))
  }
}
