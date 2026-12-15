import AppIntents
import SwiftUI
import WidgetKit

/// Starts a Recording in a fixed Mode from Control Center, the Smart Stack or
/// the Action button. One struct per Control: the system lists each by its own
/// kind, name and icon. Names start with a verb and keep to three words, as
/// the HIG asks of Action button labels.
struct StartQuickMemoControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartQuickMemo") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .memo)) {
        Label("Record Memo", systemImage: "mic.fill")
      }
    }
    .displayName("Record Memo")
    .description("Start a Quick Memo.")
  }
}

struct StartMeetingControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartMeeting") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .meeting)) {
        Label("Record Meeting", systemImage: "person.2.fill")
      }
    }
    .displayName("Record Meeting")
    .description("Start recording a meeting.")
  }
}

struct StartLectureControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartLecture") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .lecture)) {
        Label("Record Lecture", systemImage: "graduationcap.fill")
      }
    }
    .displayName("Record Lecture")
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
