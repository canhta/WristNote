import AppIntents
import SwiftUI
import WidgetKit

/// Starts a Recording in a fixed Mode from Control Center, the Smart Stack or
/// the Action button. One struct per Control: the system lists each by its own
/// kind, name and icon.
struct StartQuickMemoControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartQuickMemo") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .memo)) {
        Label("Quick Memo", systemImage: "mic.fill")
      }
    }
    .displayName("Quick Memo")
    .description("Start a Quick Memo.")
  }
}

struct StartMeetingControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartMeeting") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .meeting)) {
        Label("Meeting", systemImage: "person.2.fill")
      }
    }
    .displayName("Meeting")
    .description("Start recording a meeting.")
  }
}

struct StartLectureControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartLecture") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .lecture)) {
        Label("Lecture", systemImage: "graduationcap.fill")
      }
    }
    .displayName("Lecture")
    .description("Start recording a lecture.")
  }
}

/// Starts a Quick Memo, or stops the Recording that is open. Assign it to the
/// Action button on Apple Watch Ultra to record without looking.
struct ToggleRecordingControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(
      kind: RecordingState.toggleControlKind, provider: Provider()
    ) { isRecording in
      ControlWidgetToggle(
        "Record", isOn: isRecording, action: ToggleRecordingIntent()
      ) { isOn in
        Label(isOn ? "Recording" : "Record", systemImage: isOn ? "stop.fill" : "mic.fill")
      }
    }
    .displayName("Record")
    .description("Start a Quick Memo, or stop the Recording.")
  }

  struct Provider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
      RecordingState.isRecording
    }
  }
}
