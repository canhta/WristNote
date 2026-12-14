import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

@Suite struct DestinationRoutingTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  static let items = [
    Fixture.item(.commitment, "Send Lan the deck by Friday."),
    Fixture.item(.ask, "Minh wants the budget numbers."),
    Fixture.item(.commitment, "Book the room."),
    Fixture.item(.keyPoint, "Launch moves to May."),
  ]

  func pipeline(_ destinations: [any Destination]) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft(items: Self.items)) },
      destinations: destinations
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  /// Runs one Recording to a ready Note and returns its ID.
  func readyNote(through pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 1)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.noteID
  }

  @Test @MainActor func aDestinationReceivesOnlyTheKindsOfItemItTakes() async throws {
    let commitments = ScriptedDestination("commitments", itemKinds: [.commitment])
    let whole = ScriptedDestination("whole")
    let noteID = try await readyNote(through: pipeline([commitments, whole]))

    let delivery = try #require(commitments.deliveries.first)
    #expect(commitments.deliveries.count == 1)
    #expect(delivery.noteID == noteID)
    #expect(delivery.items.map(\.text) == ["Send Lan the deck by Friday.", "Book the room."])
    #expect(try #require(whole.deliveries.first).items.map(\.text) == Self.items.map(\.text))
  }

  @Test @MainActor func theOutcomeOfEachDeliveryIsStoredPerDestination() async throws {
    let works = ScriptedDestination("works", itemKinds: [.commitment])
    let breaks = ScriptedDestination("breaks", status: .failed)
    let noteID = try await readyNote(through: pipeline([works, breaks]))

    let note = try #require(try storedNote(noteID))
    #expect(
      note.deliveries == [
        DeliveryRecord(destination: DestinationID("works"), succeeded: true),
        DeliveryRecord(destination: DestinationID("breaks"), succeeded: false),
      ])
    #expect(note.status == .ready)
  }

  @Test @MainActor func aDestinationTurnedOffGetsNothingAndLeavesNoRecord() async throws {
    let off = ScriptedDestination("off", itemKinds: [.commitment], isEnabled: false)
    let on = ScriptedDestination("on")
    let noteID = try await readyNote(through: pipeline([off, on]))

    #expect(off.deliveries.isEmpty)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("on"), succeeded: true)
      ])
  }

  @Test @MainActor func aDestinationWithNoMatchingItemsIsNotCalled() async throws {
    let commitments = ScriptedDestination("commitments", itemKinds: [.commitment])
    let engine = ScriptedEngine(
      draft: Fixture.draft(items: [Fixture.item(.keyPoint, "Launch moves to May.")]))
    let chunks = try Fixture.chunks(count: 1)
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [commitments]
    )

    try await pipeline.receive(chunks[0])

    #expect(commitments.deliveries.isEmpty)
    #expect(try storedNote(chunks[0].metadata.noteID)?.deliveries == [])
  }

  @Test @MainActor func theWearerCanDeliverToADestinationThatIsTurnedOff() async throws {
    let reminders = ScriptedDestination("reminders", itemKinds: [.commitment], isEnabled: false)
    let pipeline = pipeline([reminders])
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("reminders"))

    #expect(reminders.deliveries.count == 1)
    #expect(
      try #require(reminders.deliveries.first).items.map(\.text) == [
        "Send Lan the deck by Friday.", "Book the room.",
      ])
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("reminders"), succeeded: true)
      ]
    )
  }

  @Test @MainActor func aNoteAlreadyDeliveredIsNotDeliveredTwice() async throws {
    let reminders = ScriptedDestination("reminders", itemKinds: [.commitment])
    let pipeline = pipeline([reminders])
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("reminders"))

    #expect(reminders.deliveries.count == 1)
    #expect(try storedNote(noteID)?.deliveries.count == 1)
  }

  @Test @MainActor func aFailedDeliveryIsTriedAgainAndItsRecordReplaced() async throws {
    let reminders = ScriptedDestination("reminders", itemKinds: [.commitment], status: .failed)
    let watch = ScriptedDestination("watch")
    let pipeline = pipeline([reminders, watch])
    let noteID = try await readyNote(through: pipeline)
    reminders.succeed(true)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("reminders"))

    #expect(reminders.deliveries.count == 2)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("watch"), succeeded: true),
        DeliveryRecord(destination: DestinationID("reminders"), succeeded: true),
      ])
  }

  @Test @MainActor func aRequestForAnUnknownDestinationOrAnUnfinishedNoteDeliversNothing()
    async throws
  {
    let reminders = ScriptedDestination("reminders", itemKinds: [.commitment], isEnabled: false)
    let pipeline = pipeline([reminders])
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("notion"))
    try await pipeline.deliver(noteID: UUID(), to: DestinationID("reminders"))

    #expect(reminders.deliveries.isEmpty)
    #expect(try storedNote(noteID)?.deliveries == [])
  }
}
