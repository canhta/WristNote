import ActivityKit
import Foundation
import NoteKit
import os

/// Starts, updates and ends the Live Activity of one Recording. The system
/// starts a Live Activity only while the app is in the foreground; updating
/// and ending work from the background too.
@MainActor final class RecordingActivityController {
  /// The running Live Activity's ID. The Activity itself is looked up where
  /// it is used, since it cannot cross into a task.
  private var current: String?
  private static let logger = Logger(category: "RecordingActivity")

  /// Starts the Recording's Live Activity, ending any left from before.
  func start(mode: Mode, glance: RecordingGlance) {
    end()
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      current =
        try Activity.request(
          attributes: RecordingActivityAttributes(mode: mode),
          content: ActivityContent(state: glance, staleDate: nil)
        ).id
    } catch {
      Self.logger.error("Live Activity did not start: \(error)")
    }
  }

  func update(_ glance: RecordingGlance) {
    guard let current else { return }
    Task.detached {
      await Self.activity(current)?.update(ActivityContent(state: glance, staleDate: nil))
    }
  }

  /// Ends the Live Activity at once.
  func end() {
    guard let current else { return }
    self.current = nil
    Task.detached { await Self.activity(current)?.end(nil, dismissalPolicy: .immediate) }
  }

  private nonisolated static func activity(_ id: String) -> Activity<RecordingActivityAttributes>? {
    Activity<RecordingActivityAttributes>.activities.first { $0.id == id }
  }
}
