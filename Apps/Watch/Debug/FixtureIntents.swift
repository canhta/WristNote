#if DEBUG
  import CaptureKit
  import Foundation
  import NoteKit

  /// The simulator cannot tap a Control, so launching with
  /// `-performIntent start-memo|start-meeting|start-lecture|toggle-on|toggle-off|open-link|pause|resume|stop|undo|mark|backdate-hour`
  /// (several, comma-separated, run three seconds apart; any other name waits)
  /// runs those Controls' intents inside the app, as the system does
  /// (`open-link` sends the complication's lecture link; `pause`, `resume`,
  /// `stop`, `undo` and `mark` press the record screen's controls, for
  /// recordings of its transitions; `backdate-hour` moves the
  /// Recording's start an hour back, for the longest elapsed time):
  ///
  ///     xcrun simctl launch <device> com.canhta.wristnote.watchkitapp \
  ///       -performIntent toggle-on,toggle-off
  enum FixtureIntents {
    @MainActor static func performIfAsked(recording: RecordingSession) {
      let arguments = ProcessInfo.processInfo.arguments
      guard let flag = arguments.firstIndex(of: "-performIntent"),
        arguments.indices.contains(flag + 1)
      else { return }
      let names = arguments[flag + 1].split(separator: ",").map(String.init)
      Task { @MainActor in
        for step in names {
          // A step ending in `~` is followed by one second, not three: `stop~,undo`
          // presses Undo inside its window.
          let name = step.hasSuffix("~") ? String(step.dropLast()) : step
          switch name {
          case "start-memo": _ = try? await StartRecordingIntent(startMode: .memo).perform()
          case "start-meeting": _ = try? await StartRecordingIntent(startMode: .meeting).perform()
          case "start-lecture": _ = try? await StartRecordingIntent(startMode: .lecture).perform()
          case "toggle-on", "toggle-off":
            let intent = ToggleRecordingIntent()
            intent.value = name == "toggle-on"
            _ = try? await intent.perform()
          case "pause": await recording.pause()
          case "resume": await recording.resume()
          case "stop": await recording.stop()
          case "undo": await recording.undo()
          case "mark": await recording.mark()
          case "backdate-hour": recording.backdate(by: 3_600)
          case "open-link":
            let link = StartRequest(mode: .lecture).url
            if let command = RecordingCommand(url: link) { RecordingCommands.submit(command) }
          default: break
          }
          try? await Task.sleep(for: .seconds(step.hasSuffix("~") ? 1 : 3))
        }
      }
    }
  }
#endif
