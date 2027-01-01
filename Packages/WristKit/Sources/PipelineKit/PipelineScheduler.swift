import Foundation
import NoteKit
import os

/// What happens to the app that the pipeline acts on.
public enum PipelineEvent: Sendable {
  /// The app started: Recordings stored before it quit are picked up.
  case launched
  /// A Chunk, from the Watch, this iPhone or an imported file, was stored.
  case chunkReceived
  /// The network path changed, as the `NetworkPath` reports it.
  case networkPathChanged(isSatisfied: Bool)
  /// The app came to the screen.
  case becameActive
  /// The app left the screen.
  case wentToBackground
  /// The system started the background run the scheduler asked for.
  case backgroundRunFired
  /// The Wearer set up an Engine, so Notes waiting for one can be made.
  case engineBecameReady
  /// The Wearer shortened how long audio is kept.
  case retentionChanged
}

/// Reports whether the network can reach the internet, now and on every
/// change. `NetworkPathMonitor` on a device, a fake in tests.
public protocol NetworkPath: Sendable {
  /// Starts reporting; `changed` is called with the current path first.
  func start(_ changed: @escaping @Sendable (_ isSatisfied: Bool) async -> Void)
}

/// Runs the system grants the app while it is suspended or quit.
/// `BackgroundProcessingRuns` on the iPhone, a fake in tests.
public protocol BackgroundRuns: Sendable {
  /// Asks for one run with a network no earlier than `date`, replacing any
  /// earlier request; nil withdraws the request.
  func request(at date: Date?) async
}

/// The order and the triggers of the iPhone pipeline's work: what it does at
/// launch, when a Chunk arrives, when the network returns, on a background
/// run, and on a clock while the app runs. The pipeline does the work; this
/// decides when.
///
/// At launch, Recordings stored before a relaunch are resumed before queued
/// Notes are processed, so a Note cut off mid-call is queued again first.
/// A Note queued for lack of a network is made the moment the network
/// returns, or from a background run while the app is not running; one
/// queued for a busy service waits out its retry date on the clock. Ready Notes
/// a Destination could not be reached for are sent the same way; while there
/// is no network they wait, so no attempt is spent on it.
public actor PipelineScheduler {
  private let pipeline: NotePipeline
  private let network: any NetworkPath
  private let backgroundRuns: any BackgroundRuns
  private let clock: any Clock<Duration>
  private let now: @Sendable () -> Date
  /// Whether the last path reported could reach the internet. Assumed at
  /// launch, so only a path that comes back after a loss counts as a return.
  private var online = true
  private var retryLoop: Task<Void, Never>?
  private let log = Logger(category: "PipelineScheduler")

  /// How long the clock waits at most between looks at stalled Recordings
  /// and queued Notes.
  static let longestWait: Duration = .seconds(60)

  public init(
    pipeline: NotePipeline,
    network: any NetworkPath,
    backgroundRuns: any BackgroundRuns,
    clock: any Clock<Duration> = ContinuousClock(),
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.pipeline = pipeline
    self.network = network
    self.backgroundRuns = backgroundRuns
    self.clock = clock
    self.now = now
  }

  deinit {
    retryLoop?.cancel()
  }

  /// Acts on one event. Returns once its work is done, except a launch,
  /// which also leaves the clock running for as long as the scheduler lives.
  public func handle(_ event: PipelineEvent) async {
    switch event {
    case .launched: await launched()
    case .chunkReceived, .wentToBackground: await requestBackgroundRun()
    case .networkPathChanged(let isSatisfied): await networkPathChanged(isSatisfied: isSatisfied)
    case .becameActive, .retentionChanged:
      await run("Enforcing audio retention") {
        try await $0.enforceRetention()
      }
    case .backgroundRunFired:
      // A task of its own, so the system cancelling the background task when
      // its time is up does not cancel an Engine call and fail its Note; the
      // app is suspended instead, and a Note cut off mid-call is queued again
      // at the next launch.
      await Task { await self.networkReturned() }.value
    case .engineBecameReady:
      await run("Processing Notes waiting for an Engine") {
        try await $0.engineBecameReady()
      }
    }
  }

  private func launched() async {
    network.start { [weak self] isSatisfied in
      await self?.handle(.networkPathChanged(isSatisfied: isSatisfied))
    }
    // Each on its own, so one that fails does not cost the launch the rest.
    await run("Resuming stored Recordings") { try await $0.resumeStoredRecordings() }
    await run("Finishing stalled Recordings") { try await $0.finishStalledRecordings() }
    await run("Processing queued Notes") { try await $0.processQueuedNotes() }
    await run("Delivering waiting Notes") { try await $0.retryDeliveries() }
    await run("Enforcing audio retention") { try await $0.enforceRetention() }
    guard retryLoop == nil else { return }
    let clock = clock
    retryLoop = Task { [weak self] in
      while !Task.isCancelled {
        guard let wait = await self?.nextWait() else { return }
        do {
          try await clock.sleep(for: wait)
        } catch {
          return
        }
        await self?.clockFired()
      }
    }
  }

  /// How long until the next queued Note or waiting delivery is due, at most
  /// `longestWait`, and at least a second.
  private func nextWait() async -> Duration {
    do {
      let note = try await pipeline.nextRetryDate()
      let delivery = try await online ? pipeline.nextDeliveryRetryDate() : nil
      guard let next = [note, delivery].compactMap({ $0 }).min() else { return Self.longestWait }
      let seconds = max(next.timeIntervalSince(now()), 1)
      return min(.seconds(seconds), Self.longestWait)
    } catch {
      log.error("Reading the next retry date failed: \(error)")
      return Self.longestWait
    }
  }

  /// Finishes the Recordings that stopped arriving, makes the queued Notes
  /// whose retry date has come, and sends the ready ones whose has.
  private func clockFired() async {
    await run("Retrying queued Notes") { pipeline in
      try await pipeline.finishStalledRecordings()
      try await pipeline.processQueuedNotes()
    }
    guard online else { return }
    await run("Delivering waiting Notes") { try await $0.retryDeliveries() }
  }

  private func networkPathChanged(isSatisfied: Bool) async {
    let returned = isSatisfied && !online
    online = isSatisfied
    guard returned else { return }
    log.info("Network returned, retrying queued Notes")
    await networkReturned()
  }

  /// Makes and sends the Notes that waited for the network, then asks for
  /// the next background run.
  private func networkReturned() async {
    await run("Retrying queued Notes") { pipeline in
      try await pipeline.finishStalledRecordings()
      try await pipeline.networkReturned()
    }
    await run("Delivering waiting Notes") {
      try await $0.retryDeliveries(networkReturned: true)
    }
    await requestBackgroundRun()
  }

  /// Asks for a background run with a network when a queued Note or a
  /// delivery waits for one, and withdraws the request when none does.
  private func requestBackgroundRun() async {
    do {
      let note = try await pipeline.backgroundRetryDate()
      let delivery = try await pipeline.nextDeliveryRetryDate()
      await backgroundRuns.request(at: [note, delivery].compactMap { $0 }.min())
    } catch {
      log.error("Scheduling the background retry failed: \(error)")
    }
  }

  private func run(
    _ what: String, _ work: (NotePipeline) async throws -> Void
  ) async {
    do {
      try await work(pipeline)
    } catch {
      log.error("\(what, privacy: .public) failed: \(error)")
    }
  }
}
