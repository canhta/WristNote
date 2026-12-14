import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// Delivery of a ready Note to one Destination on the Wearer's request, such
/// as Add to Reminders on the Note's notification.
@Suite struct DeliverOnRequestTests {
  let container: ModelContainer
  let inbox: URL

  init() throws {
    container = try Fixture.container()
    inbox = try Fixture.directory()
  }

  func pipeline(
    engine: (any Engine)?,
    destinations: [any Destination] = []
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: inbox.appending(path: "chunks")),
      audioDirectory: inbox.appending(path: "audio"),
      engine: { engine },
      destinations: destinations
    )
  }

  @Test @MainActor func aNoteDeliveredOnRequestRecordsTheDestinationAndGetsTheNote() async throws {
    let chunks = try Fixture.chunks(count: 1)
    let reminders = NamedDestination(id: "reminders")
    let pipeline = pipeline(
      engine: ScriptedEngine(draft: Fixture.draft()), destinations: [reminders])
    for chunk in chunks { try await pipeline.receive(chunk) }
    let before = await reminders.deliveries.count

    let status = try await pipeline.deliver(
      noteID: chunks[0].metadata.noteID, to: DestinationID("reminders"))

    #expect(status == .delivered)
    #expect(await reminders.deliveries.count == before + 1)
    let noteID = chunks[0].metadata.noteID
    let note = try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
    #expect(note.deliveries.filter { $0.destination == "reminders" }.count == 1)
  }

  @Test func aDestinationThatIsNotSetUpDeliversNothing() async throws {
    let chunks = try Fixture.chunks(count: 1)
    let pipeline = pipeline(engine: ScriptedEngine(draft: Fixture.draft()))
    for chunk in chunks { try await pipeline.receive(chunk) }

    let status = try await pipeline.deliver(
      noteID: chunks[0].metadata.noteID, to: DestinationID("reminders"))

    #expect(status == nil)
  }

  @Test func aNoteThatIsNotReadyIsNotDelivered() async throws {
    let chunks = try Fixture.chunks(count: 2)
    let reminders = NamedDestination(id: "reminders")
    let pipeline = pipeline(
      engine: ScriptedEngine(draft: Fixture.draft()), destinations: [reminders])
    try await pipeline.receive(chunks[0])

    let status = try await pipeline.deliver(
      noteID: chunks[0].metadata.noteID, to: DestinationID("reminders"))

    #expect(status == nil)
    #expect(await reminders.deliveries.isEmpty)
  }
}

/// A Destination under a chosen identity that accepts every delivery.
actor NamedDestination: Destination {
  nonisolated let id: DestinationID
  private(set) var deliveries: [Delivery] = []

  init(id: String) {
    self.id = DestinationID(id)
  }

  func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    deliveries.append(delivery)
    return .delivered
  }
}
