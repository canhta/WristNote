#if os(iOS)
  import BackgroundTasks
  import Foundation
  import os

  /// `BackgroundRuns` over `BGTaskScheduler`: a processing task the system
  /// starts only with a network. The app hands it to the pipeline as
  /// `PipelineEvent.backgroundRunFired` from `.backgroundTask`.
  public struct BackgroundProcessingRuns: BackgroundRuns {
    /// Listed under `BGTaskSchedulerPermittedIdentifiers` in project.yml.
    public static let taskIdentifier = "com.canhta.wristnote.retryQueuedNotes"

    private let logger = Logger(category: "BackgroundRuns")

    public init() {}

    public func request(at date: Date?) async {
      guard let date else {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
        return
      }
      let request = BGProcessingTaskRequest(identifier: Self.taskIdentifier)
      request.requiresNetworkConnectivity = true
      request.earliestBeginDate = date
      do {
        try await BGTaskScheduler.shared.submitTaskRequest(request)
      } catch {
        logger.error("Scheduling the background retry failed: \(error)")
      }
    }
  }
#endif
