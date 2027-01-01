import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import WristKitTestSupport

@testable import PipelineKit

/// A ready Note a Destination could not be reached for waits and is sent
/// again, once, while the Wearer still wants it there.
@Suite struct DeliveryRetryTests {
  static let minute: TimeInterval = 60

  let retry: OfflineRetryTests
  let webhook = ScriptedDestination("webhook", status: .unreachable)

  init() throws {
    retry = try OfflineRetryTests()
  }

  func pipeline(
    _ container: ModelContainer, backoff: BackoffSchedule = .standard
  ) -> NotePipeline {
    retry.pipeline(
      container, engine: FlakyEngine(failures: [], draft: OfflineRetryTests.draft()),
      destinations: [webhook], backoff: backoff)
  }

  @Test @MainActor func anUnreachableDestinationGetsTheNoteOnceItsWaitIsOver() async throws {
    let container = try retry.container()
    let pipeline = pipeline(container)
    let noteID = try await retry.record(pipeline)

    let waiting = try retry.note(noteID, in: container)
    #expect(waiting.status == .ready)
    #expect(!waiting.isDeliveryPending)
    #expect(
      waiting.deliveries == [
        DeliveryRecord(
          destination: .webhook, succeeded: false, failedAttempts: 1,
          retryAt: OfflineRetryTests.start.addingTimeInterval(Self.minute))
      ])

    retry.advance(59)
    try await pipeline.retryDeliveries()
    #expect(webhook.deliveries.count == 1)

    retry.advance(1)
    try await pipeline.retryDeliveries()
    #expect(webhook.deliveries.count == 2)
    #expect(
      try await pipeline.nextDeliveryRetryDate()
        == retry.clock.current.addingTimeInterval(2 * Self.minute))

    webhook.succeed(true)
    retry.advance(2 * Self.minute)
    try await pipeline.retryDeliveries()
    try await pipeline.retryDeliveries(networkReturned: true)
    #expect(webhook.deliveries.map(\.noteID) == [noteID, noteID, noteID])
    let sent = try retry.note(noteID, in: container)
    #expect(sent.deliveries == [DeliveryRecord(destination: .webhook, succeeded: true)])
    #expect(!sent.hasFailedDelivery)
    #expect(try await pipeline.nextDeliveryRetryDate() == nil)
  }

  @Test @MainActor func aDestinationTurnedOffMeanwhileGetsNothingMore() async throws {
    let container = try retry.container()
    let pipeline = pipeline(container)
    let noteID = try await retry.record(pipeline)

    webhook.turn(on: false)
    try await pipeline.retryDeliveries(networkReturned: true)

    #expect(webhook.deliveries.count == 1)
    #expect(
      try retry.note(noteID, in: container).deliveries == [
        DeliveryRecord(destination: .webhook, succeeded: false)
      ])
  }

  @Test @MainActor func aRefusedNoteWaitsForTheWearersRetry() async throws {
    webhook.succeed(false)
    let container = try retry.container()
    let pipeline = pipeline(container)
    let noteID = try await retry.record(pipeline)

    try await pipeline.retryDeliveries(networkReturned: true)
    #expect(webhook.deliveries.count == 1)
    #expect(try retry.note(noteID, in: container).hasFailedDelivery)

    webhook.succeed(true)
    try await pipeline.retryFailedDeliveries(to: .webhook)
    #expect(webhook.deliveries.count == 2)
    #expect(try !retry.note(noteID, in: container).hasFailedDelivery)
  }

  @Test @MainActor func onceTheAttemptsAreUsedUpOnlyTheWearersRetryStartsThemAgain()
    async throws
  {
    let container = try retry.container()
    let pipeline = pipeline(container, backoff: BackoffSchedule(base: 10, cap: 20, maxAttempts: 2))
    let noteID = try await retry.record(pipeline)
    try await pipeline.retryDeliveries(networkReturned: true)
    #expect(
      try retry.note(noteID, in: container).deliveries == [
        DeliveryRecord(destination: .webhook, succeeded: false)
      ])

    try await pipeline.retryFailedDeliveries(to: .webhook)
    #expect(try await pipeline.nextDeliveryRetryDate() != nil)
  }

  @Test @MainActor func theNetworkComingBackSendsWhatWaitsAndOfflineSpendsNoAttempt()
    async throws
  {
    let container = try retry.container()
    let pipeline = pipeline(container)
    let network = FakeNetworkPath()
    let backgroundRuns = FakeBackgroundRuns()
    let clock = TestClock()
    let dates = retry.clock
    let scheduler = PipelineScheduler(
      pipeline: pipeline, network: network, backgroundRuns: backgroundRuns, clock: clock,
      now: { dates.current })
    let noteID = try await retry.record(pipeline)
    await scheduler.handle(.launched)
    await network.report(isSatisfied: false)
    await scheduler.handle(.wentToBackground)
    #expect(
      backgroundRuns.requests.last == OfflineRetryTests.start.addingTimeInterval(Self.minute))

    try await waitUntil { clock.sleeperCount == 1 }
    retry.advance(Self.minute)
    clock.advance(by: .seconds(60))
    try await waitUntil { clock.sleeperCount == 1 }
    #expect(webhook.deliveries.count == 1)

    webhook.succeed(true)
    await network.report(isSatisfied: true)
    #expect(webhook.deliveries.count == 2)
    #expect(try !retry.note(noteID, in: container).hasFailedDelivery)
    #expect(backgroundRuns.requests.last == .some(nil))
    withExtendedLifetime(scheduler) {}
  }
}
