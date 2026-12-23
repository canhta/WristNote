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

  func pipeline(
    _ destinations: [any Destination], watch: (any WatchDelivery)? = nil,
    container: ModelContainer? = nil, items: [DraftItem] = DestinationRoutingTests.items
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container ?? self.container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { ScriptedEngine(draft: Fixture.draft(items: items)) },
      destinations: destinations,
      watch: watch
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
    return chunks[0].metadata.recording.noteID
  }

  @Test @MainActor func aDestinationReceivesOnlyTheKindsOfItemItTakes() async throws {
    let commitments = ScriptedDestination("commitments", takesToDos: true)
    let whole = ScriptedDestination("whole")
    let noteID = try await readyNote(through: pipeline([commitments, whole]))

    let delivery = try #require(commitments.deliveries.first)
    #expect(commitments.deliveries.count == 1)
    #expect(delivery.noteID == noteID)
    #expect(delivery.items.map(\.text) == ["Send Lan the deck by Friday.", "Book the room."])
    #expect(try #require(whole.deliveries.first).items.map(\.text) == Self.items.map(\.text))
  }

  @Test @MainActor func theOutcomeOfEachDeliveryIsStoredPerDestination() async throws {
    let works = ScriptedDestination("works", takesToDos: true)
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
    let off = ScriptedDestination("off", takesToDos: true, isEnabled: false)
    let on = ScriptedDestination("on")
    let noteID = try await readyNote(through: pipeline([off, on]))

    #expect(off.deliveries.isEmpty)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("on"), succeeded: true)
      ])
  }

  @Test @MainActor func aDestinationWithNoMatchingItemsIsNotCalled() async throws {
    let commitments = ScriptedDestination("commitments", takesToDos: true)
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
    #expect(try storedNote(chunks[0].metadata.recording.noteID)?.deliveries == [])
  }

  @Test @MainActor func theWearerCanDeliverToADestinationThatIsTurnedOff() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true, isEnabled: false)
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
    let reminders = ScriptedDestination("reminders", takesToDos: true)
    let pipeline = pipeline([reminders])
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("reminders"))

    #expect(reminders.deliveries.count == 1)
    #expect(try storedNote(noteID)?.deliveries.count == 1)
  }

  @Test @MainActor func aFailedDeliveryIsTriedAgainAndItsRecordReplaced() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true, status: .failed)
    let files = ScriptedDestination("files")
    let pipeline = pipeline([reminders, files])
    let noteID = try await readyNote(through: pipeline)
    reminders.succeed(true)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("reminders"))

    #expect(reminders.deliveries.count == 2)
    #expect(
      try storedNote(noteID)?.deliveries == [
        DeliveryRecord(destination: DestinationID("files"), succeeded: true),
        DeliveryRecord(destination: DestinationID("reminders"), succeeded: true),
      ])
  }

  @Test @MainActor func aRequestForAnUnknownDestinationOrAnUnfinishedNoteDeliversNothing()
    async throws
  {
    let reminders = ScriptedDestination("reminders", takesToDos: true, isEnabled: false)
    let pipeline = pipeline([reminders])
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: DestinationID("notion"))
    try await pipeline.deliver(noteID: UUID(), to: DestinationID("reminders"))

    #expect(reminders.deliveries.isEmpty)
    #expect(try storedNote(noteID)?.deliveries == [])
  }

  @Test @MainActor func theWatchHearsThatWhatTheWearerAskedForWasAdded() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true)
    let watch = FakeWatch()
    let pipeline = pipeline([reminders], watch: watch)
    let noteID = try await readyNote(through: pipeline)
    #expect(watch.results.isEmpty)

    try await pipeline.deliver(noteID: noteID, to: .reminders)

    #expect(
      watch.results == [
        DeliveryResult(noteID: noteID, destination: .reminders, outcome: .delivered)
      ])
  }

  @Test @MainActor func theWatchHearsAFailureAndThenTheSuccessOfTheNextTry() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true, status: .failed)
    let watch = FakeWatch()
    let pipeline = pipeline([reminders], watch: watch)
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: .reminders)
    reminders.succeed(true)
    try await pipeline.deliver(noteID: noteID, to: .reminders)

    #expect(watch.results.map(\.outcome) == [.failed, .delivered])
    #expect(watch.results.allSatisfy { $0.noteID == noteID && $0.destination == .reminders })
  }

  /// A store that cannot save, here one opened read-only, stands in for any
  /// failure to store the outcome of a delivery the Watch asked for.
  @Test func theWatchHearsAFailureWhenTheDeliveryCannotBeStored() async throws {
    let store = directory.appending(path: "notes.store")
    let writable = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(url: store, cloudKitDatabase: .none))
    let noteID = try await readyNote(through: pipeline([], container: writable))
    let readOnly = try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(url: store, allowsSave: false, cloudKitDatabase: .none))
    let reminders = ScriptedDestination("reminders", takesToDos: true)
    let watch = FakeWatch()
    let pipeline = pipeline([reminders], watch: watch, container: readOnly)

    await #expect(throws: (any Error).self) {
      try await pipeline.deliver(noteID: noteID, to: .reminders)
    }

    #expect(reminders.deliveries.count == 1)
    #expect(
      watch.results == [DeliveryResult(noteID: noteID, destination: .reminders, outcome: .failed)])
  }

  @Test @MainActor func aDestinationThatTakesNothingFromTheNoteReportsNothingToAddNotFailure()
    async throws
  {
    let followUps = ScriptedDestination("reminders", takesToDos: true, isEnabled: false)
    let watch = FakeWatch()
    let pipeline = pipeline(
      [followUps], watch: watch,
      items: [
        Fixture.item(.followUp, "Huy sends the numbers."),
        Fixture.item(.keyPoint, "Launch moves to May."),
      ])
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: .reminders)

    #expect(followUps.deliveries.isEmpty)
    #expect(
      watch.results == [
        DeliveryResult(noteID: noteID, destination: .reminders, outcome: .nothingToAdd)
      ])
  }

  @Test @MainActor func aSecondRequestForANoteAlreadyDeliveredIsAnsweredNotRepeated() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true)
    let watch = FakeWatch()
    let pipeline = pipeline([reminders], watch: watch)
    let noteID = try await readyNote(through: pipeline)

    try await pipeline.deliver(noteID: noteID, to: .reminders)
    try await pipeline.deliver(noteID: noteID, to: .reminders)

    #expect(reminders.deliveries.count == 1)
    #expect(watch.results.map(\.outcome) == [.delivered, .delivered])
  }

  @Test @MainActor func theWatchHearsThatARequestForSomethingTheiPhoneCannotDoFailed()
    async throws
  {
    let reminders = ScriptedDestination("reminders", takesToDos: true)
    let watch = FakeWatch()
    let pipeline = pipeline([reminders], watch: watch)
    let noteID = try await readyNote(through: pipeline)
    let missing = UUID()

    try await pipeline.deliver(noteID: noteID, to: DestinationID("notion"))
    try await pipeline.deliver(noteID: missing, to: .reminders)

    #expect(
      watch.results == [
        DeliveryResult(noteID: noteID, destination: DestinationID("notion"), outcome: .failed),
        DeliveryResult(noteID: missing, destination: .reminders, outcome: .failed),
      ])
  }

  /// A Note in each status short of ready, made the way the pipeline makes it.
  @MainActor func storedNote(in status: NoteStatus, destination: ScriptedDestination) async throws
    -> UUID
  {
    let engine: @Sendable () throws(EngineSelection.Block) -> any Engine =
      switch status {
      case .failed: { ScriptedEngine(.failure) }
      case .queued: needsKey
      default: { ScriptedEngine(draft: Fixture.draft(items: Self.items)) }
      }
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: engine,
      destinations: [destination]
    )
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    try await pipeline.receive(chunks[0])
    if status != .syncing { try await pipeline.receive(chunks[1]) }
    if status == .processing {
      // The app was killed while the Engine ran: the Note stays processing.
      try #require(try storedNote(noteID)).status = .processing
      try container.mainContext.save()
    }
    #expect(try storedNote(noteID)?.status == status)
    return noteID
  }

  @Test(arguments: [NoteStatus.syncing, .queued, .processing, .failed])
  @MainActor func aRequestedDeliveryOfANoteThatIsNotReadyDeliversNothing(_ status: NoteStatus)
    async throws
  {
    // Takes the whole Note, so an unready Note with no Items is no excuse.
    let files = ScriptedDestination("files", isEnabled: false)
    let noteID = try await storedNote(in: status, destination: files)

    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: needsKey,
      destinations: [files]
    )
    try await pipeline.deliver(noteID: noteID, to: DestinationID("files"))

    #expect(files.deliveries.isEmpty)
    #expect(try storedNote(noteID)?.deliveries == [])
    #expect(try storedNote(noteID)?.status == status)
  }
}
