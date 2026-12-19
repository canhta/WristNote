import ActivityKit
import AppIntents
import Foundation
import NoteKit

/// The iPhone's Live Activity for one Recording: one being recorded on this
/// iPhone, which the Wearer can pause and stop from the Lock Screen and the
/// Dynamic Island, or one being recorded on the Watch, which it only shows
/// (the Watch keeps control, PRD C4). Compiled into the app and the Live
/// Activity extension.
struct RecordingActivityAttributes: ActivityAttributes {
  typealias ContentState = RecordingGlance

  /// The iPhone or the Watch.
  let source: RecordingSource
  let mode: Mode
}

/// What the Live Activity's buttons ask the app's recording screen to do.
enum PhoneRecordingCommand: Equatable, Sendable {
  case pause
  case resume
  case stop
}

/// The one way the Live Activity's intents reach the iPhone's Recording. The
/// system runs a `LiveActivityIntent` in the app's process; commands wait in
/// the stream until `PhoneRecordingModel` reads them.
enum PhoneRecordingCommands {
  private static let channel = AsyncStream.makeStream(of: PhoneRecordingCommand.self)

  /// Read by one consumer: the app's `PhoneRecordingModel`.
  static var stream: AsyncStream<PhoneRecordingCommand> { channel.stream }

  static func submit(_ command: PhoneRecordingCommand) {
    channel.continuation.yield(command)
  }
}

/// Pauses the iPhone's Recording from its Live Activity.
struct PauseRecordingIntent: LiveActivityIntent {
  static let title = LocalizedStringResource("Pause Recording", table: "Activity")
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    PhoneRecordingCommands.submit(.pause)
    return .result()
  }
}

/// Resumes the iPhone's Recording from its Live Activity.
struct ResumeRecordingIntent: LiveActivityIntent {
  static let title = LocalizedStringResource("Resume Recording", table: "Activity")
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    PhoneRecordingCommands.submit(.resume)
    return .result()
  }
}

/// Stops the iPhone's Recording from its Live Activity. Stopping from the Lock
/// Screen has no Undo: the Wearer's tap is the decision.
struct StopRecordingIntent: LiveActivityIntent {
  static let title = LocalizedStringResource("Stop Recording", table: "Activity")
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    PhoneRecordingCommands.submit(.stop)
    return .result()
  }
}
