import AppIntents
import NoteKit

/// The Modes a Control can start a Recording in.
enum StartMode: String, AppEnum {
  case memo
  case meeting
  case lecture

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mode"
  static let caseDisplayRepresentations: [StartMode: DisplayRepresentation] = [
    .memo: "Quick Memo",
    .meeting: "Meeting",
    .lecture: "Lecture",
  ]

  var mode: Mode {
    switch self {
    case .memo: .memo
    case .meeting: .meeting
    case .lecture: .lecture
    }
  }
}

/// Starts a Recording in a Mode. A Recording cannot start from the
/// background, so the system brings the app forward first.
struct StartRecordingIntent: AppIntent {
  static let title: LocalizedStringResource = "Start Recording"
  static let supportedModes: IntentModes = .foreground(.immediate)

  @Parameter(title: "Mode")
  var startMode: StartMode

  init() {
    startMode = .memo
  }

  init(startMode: StartMode) {
    self.startMode = startMode
  }

  @MainActor func perform() async throws -> some IntentResult {
    RecordingCommands.submit(.start(startMode.mode))
    return .result()
  }
}

/// The ToggleRecording Control and the Action button: on starts a Quick Memo,
/// off stops the Recording.
struct ToggleRecordingIntent: SetValueIntent {
  static let title: LocalizedStringResource = "Toggle Recording"
  static let supportedModes: IntentModes = .foreground(.immediate)

  @Parameter(title: "Recording")
  var value: Bool

  @MainActor func perform() async throws -> some IntentResult {
    RecordingCommands.submit(value ? .start(.memo) : .stop)
    return .result()
  }
}
