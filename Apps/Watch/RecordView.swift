import NoteKit
import SwiftUI
import TransferKit

/// The Watch's main screen: a large Record button, then a timer with a
/// recording indicator, Mark, Pause and Stop, then a 3-second Undo. A paused
/// or interrupted Recording offers Resume.
///
/// Double Tap presses exactly one control per screen: the one the Wearer's
/// setting names for what the screen is showing. While a Recording is open and
/// no control is named, Double Tap does nothing, not even scroll (the app's
/// scroll view takes care of that).
struct RecordView: View {
  @Environment(RecordingModel.self) private var model
  @Environment(DoubleTapPreferences.self) private var preferences

  var body: some View {
    let doubleTap = preferences.settings.recording.control(during: model.screen.activity)
    VStack(spacing: 8) {
      switch model.screen {
      case .ready:
        ReadyView { Task { await model.start() } }
      case .recording(let startedAt):
        RecordingView(
          startedAt: startedAt, mode: model.mode, markCount: model.markCount,
          doubleTap: doubleTap,
          mark: { Task { await model.mark() } },
          pause: { Task { await model.pause() } },
          stop: { Task { await model.stop() } })
      case .stopped(_, let undoUntil):
        StoppedView(undoUntil: undoUntil) { Task { await model.undo() } }
      case .paused(let elapsed):
        BreakView(
          title: "Paused", detail: nil, elapsed: elapsed, doubleTap: doubleTap,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      case .interrupted(let elapsed):
        BreakView(
          title: "Interrupted", detail: "Tap Resume to carry on.", elapsed: elapsed,
          doubleTap: doubleTap,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      }
      if let sync = model.sync {
        SyncStatusView(progress: sync)
      }
      if let notice = model.notice {
        Text(notice)
          .font(.footnote)
          .multilineTextAlignment(.center)
      }
      if let problem = model.problem {
        Text(problem)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
    .sheet(
      isPresented: Binding(
        get: { model.explainsEtiquette },
        set: { if !$0 { model.acknowledgeEtiquette() } })
    ) {
      EtiquetteSheet { model.acknowledgeEtiquette() }
    }
  }
}

/// Shown once, the first time a Recording starts that may capture other
/// people: the Wearer, not WristNote, must tell them.
private struct EtiquetteSheet: View {
  let acknowledge: () -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: 8) {
        Text("Tell people you're recording")
          .font(.headline)
          .multilineTextAlignment(.center)
        Text(
          "It's up to you to tell the people you record, and in some places the law requires their consent. Meetings play a short sound when they start."
        )
        .font(.footnote)
        Button("Got it", action: acknowledge)
          .buttonStyle(.borderedProminent)
      }
    }
  }
}

/// The Wearer's switch for the sound a meeting Recording plays when it starts.
struct StartSoundToggle: View {
  @AppStorage(RecordingNotice.startSoundKey) private var playsStartSound = true

  var body: some View {
    Toggle("Meeting start sound", isOn: $playsStartSound)
      .font(.footnote)
  }
}

/// "Syncing x/y" while the latest Recording's Chunks travel to the iPhone.
private struct SyncStatusView: View {
  let progress: SyncProgress

  var body: some View {
    Group {
      if progress.isComplete {
        Label("Sent to iPhone", systemImage: "checkmark")
      } else {
        Text("Syncing \(progress.deliveredChunks)/\(progress.sentChunks)")
          .monospacedDigit()
      }
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
  }
}

private struct ReadyView: View {
  let record: () -> Void

  var body: some View {
    Button(action: record) {
      Image(systemName: "mic.fill")
        .font(.largeTitle)
        .imageScale(.large)
        .frame(width: 120, height: 120)
    }
    .buttonStyle(.borderedProminent)
    .buttonBorderShape(.circle)
    .tint(.red)
    .accessibilityLabel("Record")
  }
}

private struct RecordingView: View {
  let startedAt: Date
  let mode: Mode
  let markCount: Int
  let doubleTap: RecordingControl?
  let mark: () -> Void
  let pause: () -> Void
  let stop: () -> Void

  var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(.red)
        .frame(width: 10, height: 10)
        .accessibilityLabel("Recording")
      Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
        .font(.title2.monospacedDigit())
    }
    // One element that reads "Recording" and then the elapsed time.
    .accessibilityElement(children: .combine)
    if let title = mode.title {
      Text(title)
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    HStack {
      Button(action: mark) {
        Label("Mark", systemImage: "flag.fill")
          .labelStyle(.iconOnly)
      }
      .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .mark)
      .accessibilityLabel("Mark")
      Button(action: pause) {
        Label("Pause", systemImage: "pause.fill")
          .labelStyle(.iconOnly)
      }
      .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .pause)
      .accessibilityLabel("Pause")
    }
    if markCount > 0 {
      Text(markCount == 1 ? "1 Mark" : "\(markCount) Marks")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    Button(action: stop) {
      Label("Stop", systemImage: "stop.fill")
    }
    .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .stop)
    .tint(.red)
  }
}

/// A Recording that is waiting: paused by the Wearer, or interrupted by a call.
private struct BreakView: View {
  let title: String
  let detail: String?
  let elapsed: TimeInterval
  let doubleTap: RecordingControl?
  let resume: () -> Void
  let stop: () -> Void

  var body: some View {
    Text(title)
      .font(.headline)
    Text(Duration.seconds(Int(elapsed)), format: .time(pattern: .minuteSecond))
      .font(.title3.monospacedDigit())
      .foregroundStyle(.secondary)
    if let detail {
      Text(detail)
        .font(.footnote)
        .multilineTextAlignment(.center)
    }
    Button(action: resume) {
      Label("Resume", systemImage: "mic.fill")
    }
    .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .resume)
    .tint(.red)
    Button(action: stop) {
      Label("Stop", systemImage: "stop.fill")
    }
  }
}

private struct StoppedView: View {
  let undoUntil: Date
  let undo: () -> Void

  var body: some View {
    Text("Stopped")
      .font(.headline)
    Button(action: undo) {
      Label("Undo", systemImage: "arrow.uturn.backward")
    }
    Text(timerInterval: Date.now...undoUntil, countsDown: true)
      .font(.footnote.monospacedDigit())
      .foregroundStyle(.secondary)
  }
}

extension Mode {
  /// Nil for `auto`: the Wearer chose nothing, so there is nothing to say.
  fileprivate var title: String? {
    switch self {
    case .memo: "Quick Memo"
    case .meeting: "Meeting"
    case .lecture: "Lecture"
    case .auto: nil
    }
  }
}

#Preview {
  RecordView()
    .environment(
      RecordingModel(
        noteArrived: { _ in }, settingsArrived: { _ in }, promptArrived: { _ in },
        deliveryArrived: { _ in },
        evidence: ClipStore(
          directory: FileManager.default.temporaryDirectory.appending(path: "Evidence")),
        evidenceChanged: { _ in }, questions: QuestionModel())
    )
    .environment(DoubleTapPreferences())
}
