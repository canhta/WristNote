import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// A Note queued for lack of a network is tried again as soon as the network
/// returns, in the foreground or from a background task, instead of waiting
/// out its backoff. A Note queued for a busy service still waits.
@Suite struct NetworkReturnTests {
  let retry: OfflineRetryTests

  init() throws {
    retry = try OfflineRetryTests()
  }

  @Test @MainActor func aNoteQueuedForLackOfANetworkIsMadeAsSoonAsTheNetworkReturns()
    async throws
  {
    let container = try retry.container()
    let engine = FlakyEngine(failures: [EngineError.network], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    let noteID = try await retry.record(pipeline)
    #expect(try retry.note(noteID, in: container).status == .queued)

    retry.advance(5)
    try await pipeline.networkReturned()

    #expect(await engine.inputs.count == 2)
    let note = try retry.note(noteID, in: container)
    #expect(note.status == .ready)
    #expect(note.retryAt == nil)
  }

  @Test @MainActor func aNoteQueuedForABusyServiceStillWaitsOutItsBackoff() async throws {
    let container = try retry.container()
    let engine = FlakyEngine(
      failures: [EngineError.serviceUnavailable(status: 503)], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    let noteID = try await retry.record(pipeline)

    retry.advance(5)
    try await pipeline.networkReturned()

    #expect(await engine.inputs.count == 1)
    #expect(try retry.note(noteID, in: container).status == .queued)

    retry.advance(55)
    try await pipeline.networkReturned()
    #expect(try retry.note(noteID, in: container).status == .ready)
  }

  @Test @MainActor
  func aNoteThatFailsForABusyServiceAfterANetworkFailureNoLongerWaitsForTheNetwork()
    async throws
  {
    let container = try retry.container()
    let engine = FlakyEngine(
      failures: [EngineError.network, EngineError.rateLimited], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    let noteID = try await retry.record(pipeline)

    try await pipeline.networkReturned()
    #expect(await engine.inputs.count == 2)
    #expect(try retry.note(noteID, in: container).status == .queued)

    try await pipeline.networkReturned()
    #expect(await engine.inputs.count == 2)
  }

  @Test @MainActor func aBackgroundTaskIsWantedAtOnceForANoteWaitingForTheNetwork()
    async throws
  {
    let container = try retry.container()
    let engine = FlakyEngine(failures: [EngineError.network], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    _ = try await retry.record(pipeline)

    #expect(try await pipeline.backgroundRetryDate() == OfflineRetryTests.start)
  }

  @Test @MainActor func aBackgroundTaskIsWantedWhenTheBackoffOfABusyServiceEnds() async throws {
    let container = try retry.container()
    let engine = FlakyEngine(failures: [EngineError.rateLimited], draft: OfflineRetryTests.draft())
    let pipeline = retry.pipeline(container, engine: engine)
    _ = try await retry.record(pipeline)

    #expect(
      try await pipeline.backgroundRetryDate() == OfflineRetryTests.start.addingTimeInterval(60))
  }

  @Test @MainActor func noBackgroundTaskIsWantedWhenNothingWaitsOrANoteWaitsForAnEngine()
    async throws
  {
    let container = try retry.container()
    let engine = FlakyEngine(failures: [], draft: OfflineRetryTests.draft())
    let made = retry.pipeline(container, engine: engine)
    _ = try await retry.record(made)
    #expect(try await made.backgroundRetryDate() == nil)

    let other = try retry.container("other")
    let noEngine = NotePipeline(
      modelContainer: other,
      inbox: ChunkInbox(directory: retry.directory.appending(path: "other-chunks")),
      audioDirectory: retry.directory.appending(path: "other-audio"),
      engine: needsKey,
      destinations: []
    )
    _ = try await retry.record(noEngine)
    #expect(try await noEngine.backgroundRetryDate() == nil)
  }
}
