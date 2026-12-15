import BackgroundTasks
import Foundation
import Network
import NoteKit
import PipelineKit
import Synchronization
import os

/// Tries queued Notes again when the network can carry them: while the app
/// runs, the moment the network returns; while it is suspended or quit, from
/// a background processing task the system starts only with a network.
final class QueuedNoteRetry: Sendable {
  /// The processing task the app handles with `.backgroundTask`; listed under
  /// `BGTaskSchedulerPermittedIdentifiers` in project.yml.
  static let taskIdentifier = "com.canhta.wristnote.retryQueuedNotes"

  private let pipeline: NotePipeline
  private let monitor = NWPathMonitor()
  /// Whether the last path the monitor reported could reach the internet.
  private let online = Mutex(true)
  private static let logger = Logger(category: "QueuedNoteRetry")

  init(pipeline: NotePipeline) {
    self.pipeline = pipeline
  }

  /// Starts watching the network.
  func start() {
    monitor.pathUpdateHandler = { [weak self] path in
      self?.pathChanged(isSatisfied: path.status == .satisfied)
    }
    monitor.start(queue: DispatchQueue(label: "com.canhta.wristnote.network"))
  }

  /// Asks the system for a background run with a network when a queued Note
  /// waits for one, and withdraws the request when none does.
  func schedule() async {
    do {
      guard let date = try await pipeline.backgroundRetryDate() else {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
        return
      }
      let request = BGProcessingTaskRequest(identifier: Self.taskIdentifier)
      request.requiresNetworkConnectivity = true
      request.earliestBeginDate = date
      try await BGTaskScheduler.shared.submitTaskRequest(request)
    } catch {
      Self.logger.error("Scheduling the background retry failed: \(error)")
    }
  }

  /// The background task's work. It runs in a task of its own, so the
  /// system cancelling the background task when its time is up does not
  /// cancel an Engine call and fail its Note; the app is suspended instead,
  /// and a Note cut off mid-call is queued again at the next launch.
  func runInBackground() async {
    await Task { await retry() }.value
  }

  private func pathChanged(isSatisfied: Bool) {
    let returned = online.withLock { online in
      defer { online = isSatisfied }
      return isSatisfied && !online
    }
    guard returned else { return }
    Self.logger.info("Network returned, retrying queued Notes")
    Task { await retry() }
  }

  /// Runs the queued Notes once and schedules the next background run.
  private func retry() async {
    do {
      try await pipeline.finishStalledRecordings()
      try await pipeline.networkReturned()
    } catch {
      Self.logger.error("Retrying queued Notes failed: \(error)")
    }
    await schedule()
  }
}
