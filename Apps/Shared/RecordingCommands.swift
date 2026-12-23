import Foundation
import NoteKit

/// What a Control or the Action button asks the Watch app to do.
enum RecordingCommand: Equatable, Sendable {
  case start(Mode)
  case stop

  /// The command a complication's link stands for; nil for any other link.
  init?(url: URL) {
    guard let request = StartRequest(url: url) else { return nil }
    self = .start(request.mode)
  }
}

/// The one way a Control's intent reaches the Watch app. Intents run inside
/// the app's process, which may still be launching; commands wait in the
/// stream until the app hands them to its `RecordingSession`.
enum RecordingCommands {
  private static let channel = AsyncStream.makeStream(of: RecordingCommand.self)

  /// Read by one consumer: the Watch app, for its `RecordingSession`.
  static var stream: AsyncStream<RecordingCommand> { channel.stream }

  static func submit(_ command: RecordingCommand) {
    channel.continuation.yield(command)
  }
}
