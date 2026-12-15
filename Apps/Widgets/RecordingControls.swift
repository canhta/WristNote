import AppIntents
import DesignKit
import NoteKit
import SwiftUI
import WidgetKit

/// Starts a Recording in a fixed Mode from Control Center, the Smart Stack or
/// the Action button. One struct per Control: the system lists each by its own
/// kind, name and icon. Names start with a verb and keep to three words, as
/// the HIG asks of Action button labels. Each shows its Mode's glyph, the
/// same one the Note list uses (DESIGN.md).
struct StartMemoControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartMemo") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .memo)) {
        Label("Record Memo", systemImage: Mode.memo.systemImage)
      }
    }
    .displayName(LocalizedStringResource("Record Memo"))
    .description(LocalizedStringResource("Start recording a memo."))
  }
}

struct StartMeetingControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartMeeting") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .meeting)) {
        Label("Record Meeting", systemImage: Mode.meeting.systemImage)
      }
    }
    .displayName(LocalizedStringResource("Record Meeting"))
    .description(LocalizedStringResource("Start recording a meeting."))
  }
}

struct StartLectureControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.canhta.wristnote.StartLecture") {
      ControlWidgetButton(action: StartRecordingIntent(startMode: .lecture)) {
        Label("Record Lecture", systemImage: Mode.lecture.systemImage)
      }
    }
    .displayName(LocalizedStringResource("Record Lecture"))
    .description(LocalizedStringResource("Start recording a lecture."))
  }
}

/// Starts a memo, or stops the Recording that is open. Assign it to the
/// Action button on Apple Watch Ultra to record without looking.
struct ToggleRecordingControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(
      kind: RecordingState.toggleControlKind, provider: Provider()
    ) { isRecording in
      ControlWidgetToggle(
        "Record", isOn: isRecording, action: ToggleRecordingIntent()
      ) { isOn in
        Label(
          isOn ? LocalizedStringKey("Recording") : LocalizedStringKey("Record"),
          systemImage: isOn ? "stop.fill" : "mic.fill")
      }
      // Red only while the microphone is on (DESIGN.md, Colour).
      .tint(Palette.live)
    }
    .displayName(LocalizedStringResource("Record"))
    .description(LocalizedStringResource("Start a memo, or stop the Recording."))
  }

  struct Provider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
      RecordingState.isRecording
    }
  }
}
