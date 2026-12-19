import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// What the Wearer is told about a Note when they may not be in the app
/// (#113): once that it is ready, once that it waits or failed, removed
/// when it becomes ready, and a failed delivery only where no screen shows it.
@Suite struct PipelineNotificationTests {
  let container: ModelContainer
  let directory: URL
  let notifier = FakeNotifier()

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  static let draft = Fixture.draft(items: [
    Fixture.item(.commitment, "Send the deck."), Fixture.item(.keyPoint, "Launch moves."),
  ])

  func pipeline(
    engine: @escaping @Sendable () -> (any Engine)?,
    destinations: [any Destination] = [], showsNoteText: Bool = true
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: engine,
      destinations: destinations,
      notifier: notifier,
      showsNoteText: { showsNoteText }
    )
  }

  func record(_ pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 1, mode: .memo)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  @Test func aReadyNoteIsNotifiedOnceWithItsCommitments() async throws {
    let engine = ScriptedEngine(draft: Self.draft)
    let noteID = try await record(pipeline(engine: { engine }))

    #expect(notifier.posted.count == 1)
    let ready = try #require(notifier.posted.first)
    #expect(ready.identifier == noteID.uuidString)
    #expect(ready.categoryIdentifier == NoteNotification.readyCategory)
    #expect(ready.body.hasPrefix("1 Commitment: "))
    #expect(ready.relevanceScore == 1)
  }

  @Test func withNoteTextOffTheTitleIsGeneric() async throws {
    let engine = ScriptedEngine(draft: Self.draft)
    _ = try await record(pipeline(engine: { engine }, showsNoteText: false))

    #expect(notifier.posted.map(\.title) == ["Note Ready"])
  }

  @Test func aNoteWaitingForAKeyIsNotifiedOnceAndRemovedWhenItIsReady() async throws {
    let engine = ScriptedEngine(draft: Self.draft)
    let hasKey = Changeable(false)
    let pipeline = pipeline(engine: { hasKey.current ? engine : nil })
    let noteID = try await record(pipeline)
    try await pipeline.processQueuedNotes()
    try await pipeline.processQueuedNotes()

    let waiting = NoteNotificationContent.waitingIdentifier(noteID)
    #expect(notifier.posted.map(\.identifier) == [waiting])
    #expect(notifier.posted.first?.categoryIdentifier == NoteNotification.needsKeyCategory)

    hasKey.current = true
    try await pipeline.processQueuedNotes()

    #expect(notifier.shown == [noteID.uuidString])
    #expect(notifier.posted.map(\.identifier) == [waiting, noteID.uuidString])
  }

  @Test func aNoteThatKeepsFailingIsNotifiedOnlyOnce() async throws {
    let engine = FlakyEngine(
      failures: [EngineError.network, EngineError.network], draft: Self.draft)
    let pipeline = pipeline(engine: { engine })
    let noteID = try await record(pipeline)
    try await pipeline.retry(noteID: noteID)

    let posted = notifier.posted
    #expect(posted.map(\.identifier) == [NoteNotificationContent.waitingIdentifier(noteID)])
    #expect(posted.first?.categoryIdentifier == NoteNotification.waitingCategory)
    #expect(posted.first?.body.contains("WristNote tries again on its own.") == true)
    #expect(posted.first?.request.content.interruptionLevel == .active)

    try await pipeline.retry(noteID: noteID)
    #expect(notifier.shown == [noteID.uuidString])
  }

  @Test func aFailedAutomaticDeliveryOfToDosIsNotifiedAndATryAgainThatWorksRemovesIt()
    async throws
  {
    let reminders = ScriptedDestination("reminders", takesToDos: true, status: .failed)
    let engine = ScriptedEngine(draft: Self.draft)
    let pipeline = pipeline(engine: { engine }, destinations: [reminders])
    let noteID = try await record(pipeline)

    let failed = NoteNotificationContent.deliveryFailedIdentifier(noteID)
    #expect(notifier.shown == [noteID.uuidString, failed])

    reminders.succeed(true)
    try await pipeline.deliver(noteID: noteID, to: .reminders, notifyingFailure: true)

    #expect(notifier.shown == [noteID.uuidString])
  }

  @Test func aDeliveryAskedForInTheAppOrOnTheWatchIsNotNotified() async throws {
    let reminders = ScriptedDestination(
      "reminders", takesToDos: true, isEnabled: false, status: .failed)
    let engine = ScriptedEngine(draft: Self.draft)
    let pipeline = pipeline(engine: { engine }, destinations: [reminders])
    let noteID = try await record(pipeline)

    try await pipeline.deliver(noteID: noteID, to: .reminders)

    #expect(notifier.shown == [noteID.uuidString])
    try await pipeline.deliver(noteID: noteID, to: .reminders, notifyingFailure: true)
    #expect(notifier.shown.last == NoteNotificationContent.deliveryFailedIdentifier(noteID))
    #expect(notifier.posted.count == 2)
  }
}
