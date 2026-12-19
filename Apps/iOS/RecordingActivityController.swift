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
  private let source: RecordingSource
  private static let logger = Logger(category: "RecordingActivity")

  init(source: RecordingSource = .iPhone) {
    self.source = source
  }

  var isRunning: Bool { current != nil }

  /// Starts the Recording's Live Activity, ending any left from before.
  func start(mode: Mode, glance: RecordingGlance) {
    end()
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      current =
        try Activity.request(
          attributes: RecordingActivityAttributes(source: source, mode: mode),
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

  /// Ends the Live Activity: at once, or showing `glance` for a while.
  func end(_ glance: RecordingGlance? = nil, lingering: Duration = .zero) {
    guard let current else { return }
    self.current = nil
    let content = glance.map { ActivityContent(state: $0, staleDate: nil) }
    let policy: ActivityUIDismissalPolicy =
      lingering == .zero
      ? .immediate : .after(.now.addingTimeInterval(TimeInterval(lingering.components.seconds)))
    Task.detached { await Self.activity(current)?.end(content, dismissalPolicy: policy) }
  }

  private nonisolated static func activity(_ id: String) -> Activity<RecordingActivityAttributes>? {
    Activity<RecordingActivityAttributes>.activities.first { $0.id == id }
  }
}
