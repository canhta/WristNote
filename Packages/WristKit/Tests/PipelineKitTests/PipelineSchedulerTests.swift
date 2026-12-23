import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// The order and triggers of the pipeline's work, driven by app events
/// through `PipelineScheduler`, with the network, background runs and the
/// clock as fakes.
@Suite struct PipelineSchedulerTests {
  let retry: OfflineRetryTests
  let network = FakeNetworkPath()
  let backgroundRuns = FakeBackgroundRuns()
  let clock = TestClock()

  init() throws {
    retry = try OfflineRetryTests()
  }

  func scheduler(_ pipeline: NotePipeline) -> PipelineScheduler {
    let dates = retry.clock
    return PipelineScheduler(
      pipeline: pipeline, network: network, backgroundRuns: backgroundRuns, clock: clock,
      now: { dates.current })
  }

  @Test @MainActor func atLaunchANoteCutOffMidCallIsQueuedAgainBeforeQueuedNotesAreMade()
    async throws
  {
    let container = try retry.container()
    let noEngine = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: retry.directory.appending(path: "chunks")),
      audioDirectory: retry.directory.appending(path: "audio"), engine: needsKey, destinations: [])
    let noteID = try await retry.record(noEngine)
    // The app quit while the Engine was making the Note.
    let cutOff = try retry.note(noteID, in: container)
    cutOff.status = .processing
    try container.mainContext.save()

    let engine = FlakyEngine(failures: [], draft: OfflineRetryTests.draft())
    let relaunched = retry.pipeline(container, engine: engine)
    await scheduler(relaunched).handle(.launched)

    #expect(try retry.note(noteID, in: container).status == .ready)
    #expect(await engine.inputs.count == 1)
  }

  @Test @MainActor func aNoteQueuedOfflineIsMadeWhenTheNetworkReturns() async throws {
    let container = try retry.container()
    let engine = FlakyEngine(failures: [EngineError.network], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    let noteID = try await retry.record(pipeline)
    let scheduler = scheduler(pipeline)
    await scheduler.handle(.launched)

    // The first path after launch is not a return.
    await network.report(isSatisfied: true)
    #expect(try retry.note(noteID, in: container).status == .queued)

    await network.report(isSatisfied: false)
    await network.report(isSatisfied: true)

    #expect(try retry.note(noteID, in: container).status == .ready)
    #expect(await engine.inputs.count == 2)
    #expect(backgroundRuns.requests.last == .some(nil))
  }

  @Test @MainActor func aNoteQueuedOfflineIsMadeByTheBackgroundRunAskedForOnLeavingTheScreen()
    async throws
  {
    let container = try retry.container()
    let engine = FlakyEngine(failures: [EngineError.network], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    let noteID = try await retry.record(pipeline)
    let scheduler = scheduler(pipeline)

    await scheduler.handle(.wentToBackground)
    #expect(backgroundRuns.requests == [retry.clock.current])

    await scheduler.handle(.backgroundRunFired)
    #expect(try retry.note(noteID, in: container).status == .ready)
    #expect(backgroundRuns.requests.last == .some(nil))
  }

  @Test @MainActor func aNoteQueuedForABusyServiceIsMadeWhenItsRetryDateComesWhileTheAppRuns()
    async throws
  {
    let container = try retry.container()
    let engine = FlakyEngine(
      failures: [EngineError.serviceUnavailable(status: 503)], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    let noteID = try await retry.record(pipeline)
    let scheduler = scheduler(pipeline)
    await scheduler.handle(.launched)
    #expect(try retry.note(noteID, in: container).status == .queued)

    try await waitUntil { clock.sleeperCount == 1 }
    retry.advance(60)
    clock.advance(by: .seconds(60))

    try await waitUntil { (try? retry.note(noteID, in: container).status) == .ready }
    withExtendedLifetime(scheduler) {}
  }
}
