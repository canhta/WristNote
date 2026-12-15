import AppIntents
import NoteKit

/// The Modes a Control can start a Recording in.
enum StartMode: String, AppEnum {
  case memo
  case meeting
  case lecture

  static let typeDisplayRepresentation = TypeDisplayRepresentation(
    name: LocalizedStringResource("Mode", table: "Intents"))
  static let caseDisplayRepresentations: [StartMode: DisplayRepresentation] = [
    .memo: DisplayRepresentation(title: LocalizedStringResource("Memo", table: "Intents")),
    .meeting: DisplayRepresentation(title: LocalizedStringResource("Meeting", table: "Intents")),
    .lecture: DisplayRepresentation(title: LocalizedStringResource("Lecture", table: "Intents")),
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
  static let title = LocalizedStringResource("Start Recording", table: "Intents")
  static let supportedModes: IntentModes = .foreground(.immediate)

  @Parameter(title: LocalizedStringResource("Mode", table: "Intents"))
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

/// The ToggleRecording Control and the Action button: on starts a memo,
/// off stops the Recording.
struct ToggleRecordingIntent: SetValueIntent {
  static let title = LocalizedStringResource("Toggle Recording", table: "Intents")
  static let supportedModes: IntentModes = .foreground(.immediate)

  @Parameter(title: LocalizedStringResource("Recording", table: "Intents"))
  var value: Bool

  @MainActor func perform() async throws -> some IntentResult {
    RecordingCommands.submit(value ? .start(.memo) : .stop)
    return .result()
  }
}
