import DesignKit
import NoteKit
import SwiftUI
import TransferKit

/// The Watch's main screen, told by the voice ring (DESIGN.md): the red
/// record control in an ink ring; while recording, the elapsed time over a
/// red ring that swells with the microphone's level around Stop, with Mark and
/// Pause in the bottom toolbar; after Stop, the ring drains over the 3-second
/// Undo; then it fills as the Recording reaches the iPhone. A paused or
/// interrupted Recording offers Resume.
///
/// Double Tap presses exactly one control per screen: the one the Wearer's
/// setting names for what the screen is showing. While a Recording is open and
/// no control is named, Double Tap does nothing, not even scroll (the app's
/// scroll view takes care of that).
struct RecordView: View {
  @Environment(RecordingModel.self) private var model
  @Environment(DoubleTapPreferences.self) private var preferences
  @Environment(WatchTemplates.self) private var templates
  @Environment(WatchNotes.self) private var notes
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    let doubleTap = preferences.settings.recording.control(during: model.screen.activity)
    VStack(spacing: Spacing.s) {
      switch model.screen {
      case .ready:
        ReadyView { Task { await model.start() } }
        // Right under the ring, where the latest Recording is: the Wearer
        // never wonders whether it was saved. Before the first Note, the
        // same line says where Notes will be.
        if let sync = model.sync {
          LatestRecordingLine(progress: sync)
        } else if notes.recent.isEmpty {
          Text("Your Notes appear below after you stop.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
      case .recording(let startedAt):
        RecordingView(
          startedAt: startedAt, mode: model.mode,
          templateName: templates.name(for: model.mode, at: startedAt),
          markCount: model.markCount,
          level: model.inputLevel, doubleTap: doubleTap,
          mark: { Task { await model.mark() } },
          pause: { Task { await model.pause() } },
          stop: { Task { await model.stop() } })
      case .stopped(_, let undoUntil):
        StoppedView(undoUntil: undoUntil) { Task { await model.undo() } }
      case .paused(let elapsed):
        BreakView(
          title: LocalizedStringKey("Paused"), detail: nil, elapsed: elapsed, doubleTap: doubleTap,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      case .interrupted(let elapsed):
        BreakView(
          title: LocalizedStringKey("Interrupted"),
          detail: LocalizedStringKey("Tap Resume to carry on."), elapsed: elapsed,
          doubleTap: doubleTap,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      }
      if let notice = model.notice {
        Text(notice)
          .font(.footnote)
          .multilineTextAlignment(.center)
      }
      if let problem = model.problem {
        ProblemLabel(problem)
          .font(.footnote)
      }
    }
    .animation(motion.animation(.state), value: model.screen)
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
      VStack(spacing: Spacing.s) {
        Image(systemName: "person.2.wave.2.fill")
          .font(.title2)
          .foregroundStyle(Palette.accent)
          .accessibilityHidden(true)
        Text("Tell people you're recording")
          .font(.headline)
          .multilineTextAlignment(.center)
        Text(
          "It's up to you to tell the people you record, and in some places the law requires their consent. Meetings play a short sound when they start."
        )
        .font(.footnote)
        Button("Got it", action: acknowledge)
          .buttonStyle(.glassProminent)
          .tint(Palette.accentFill)
      }
    }
  }
}

/// The Watch's few settings, off the main screen.
struct WatchSettingsView: View {
  var body: some View {
    List {
      StartSoundToggle()
    }
    .navigationTitle("Settings")
  }
}

/// The Wearer's switch for the sound a meeting Recording plays when it starts.
struct StartSoundToggle: View {
  @AppStorage(RecordingNotice.startSoundKey) private var playsStartSound = true

  var body: some View {
    Toggle("Meeting start sound", isOn: $playsStartSound)
  }
}

/// Where the latest Recording is, on one line under the ring: the voice ring
/// filling as its Chunks reach the iPhone, "Sent to iPhone", then the Note's
/// own state as the iPhone reports it, and its title once it is ready, which
/// opens it. A failed Note says its Recording is safe.
private struct LatestRecordingLine: View {
  let progress: SyncProgress
  @Environment(WatchNotes.self) private var notes
  @Environment(\.motionPolicy) private var motion

  private var note: WatchNote? { notes.recent.first { $0.noteID == progress.noteID } }

  var body: some View {
    Group {
      if let note {
        noteLine(note)
      } else if progress.isComplete {
        HStack(spacing: Spacing.xs) {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Palette.accent)
            .transition(.symbolEffect(.drawOn))
          Text("Sent to iPhone")
        }
      } else {
        HStack(spacing: Spacing.s) {
          // Until the iPhone has acknowledged a Chunk there is no progress to
          // show, and an empty ring reads as nothing happening.
          Group {
            if progress.deliveredChunks == 0 {
              ProgressView()
                .tint(Palette.accent)
            } else {
              VoiceRing(
                .progress(Double(progress.deliveredChunks) / Double(max(progress.sentChunks, 1))),
                tint: Palette.accent
              )
            }
          }
          .frame(width: VoiceRing.syncStatusDiameter, height: VoiceRing.syncStatusDiameter)
          Text("Sending to iPhone")
        }
      }
    }
    .labelStyle(.tight)
    .font(.footnote)
    .foregroundStyle(.secondary)
    .multilineTextAlignment(.leading)
    .fixedSize(horizontal: false, vertical: true)
    .animation(motion.animation(.state), value: progress.isComplete)
    .animation(motion.animation(.state), value: note?.status)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private func noteLine(_ note: WatchNote) -> some View {
    if let status = StatusIndicator(status: note.status) {
      VStack(spacing: Spacing.xxs) {
        StatusLabel(status)
          .fontWeight(.semibold)
        if note.status == .failed {
          Text("The Recording is safe on your iPhone.")
            .multilineTextAlignment(.center)
        }
      }
    } else {
      NavigationLink(value: note) {
        Label {
          Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
            .foregroundStyle(.primary)
            .lineLimit(2)
        } icon: {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Palette.accent)
        }
      }
      .buttonStyle(.plain)
      .hiddenInAlwaysOn()
    }
  }
}

/// The record control at rest: a neutral glass button with an ink
/// microphone, in an ink ring, the place the Wearer's voice will go. Red
/// appears only once the microphone is on.
private struct ReadyView: View {
  let record: () -> Void

  var body: some View {
    MicControl(systemImage: "mic.fill", label: LocalizedStringKey("Record"), action: record)
  }
}

/// The microphone while it is off: an ink glyph on neutral glass, in the ink
/// ring at rest. Record and Resume both start it.
private struct MicControl: View {
  let systemImage: String
  let label: LocalizedStringKey
  var doubleTap = false
  let action: () -> Void

  var body: some View {
    ZStack {
      VoiceRing(.level(0), tint: Palette.accent, presentation: .resting)
        .frame(width: RecordControl.ring, height: RecordControl.ring)
      Button(action: action) {
        Image(systemName: systemImage)
          .font(.largeTitle)
          .foregroundStyle(Palette.accent)
          .frame(width: RecordControl.button, height: RecordControl.button)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .handGestureShortcut(.primaryAction, isEnabled: doubleTap)
      .accessibilityLabel(Text(label))
    }
  }
}

/// Sizes of the Watch's central control: the voice ring and the button in it.
private enum RecordControl {
  static let ring: CGFloat = 100
  /// The label's size; the glass button draws its circle a little outside it,
  /// filling the ring but for a hairline of black, so the whole ring is the
  /// target.
  static let button: CGFloat = 64
  /// How far in from each edge the bottom toolbar's Mark and Pause reach.
  static let toolbarInset: CGFloat = 44
}

/// The red dot that says the microphone is on: full red, pulsing gently in size;
/// steady under Reduce Motion and in Always On.
private struct LiveDot: View {
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    let dot = Image(systemName: "circle.fill")
      .font(.caption2)
      .foregroundStyle(Palette.live)
      .accessibilityHidden(true)
    // The pulse is in size, not colour: every frame stays full system red,
    // so the dot never reads as a dim maroon.
    if motion.playsSymbolEffects && !isLuminanceReduced {
      dot.phaseAnimator([1.0, 0.8]) { view, scale in
        view.scaleEffect(scale)
      } animation: { _ in
        .easeInOut(duration: 0.9)
      }
    } else {
      dot
    }
  }
}

/// Seconds since `startedAt`, at display size in rounded numerals; whole
/// minutes in Always On. The red dot breathes while recording.
private struct ElapsedView: View {
  let startedAt: Date
  var mode = Mode.auto
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    TimelineView(.periodic(from: startedAt, by: 1)) { context in
      let seconds = Int(context.date.timeIntervalSince(startedAt))
      Text(ElapsedTime.text(seconds: seconds, luminanceReduced: isLuminanceReduced))
        .font(Typography.liveNumerals(.title2))
        .contentTransition(.numericText())
        .animation(motion.animation(.feedback), value: seconds)
        .accessibilityLabel(
          mode.wearerName().map { Text("Recording a \($0)") } ?? Text("Recording")
        )
        .accessibilityValue(
          Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds])))
    }
  }
}

private struct RecordingView: View {
  let startedAt: Date
  let mode: Mode
  let templateName: String?
  let markCount: Int
  let level: Double
  let doubleTap: RecordingControl?
  let mark: () -> Void
  let pause: () -> Void
  let stop: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    let presentation = LevelPresentation(
      reduceMotion: reduceMotion, luminanceReduced: isLuminanceReduced)
    HStack(spacing: Spacing.xs) {
      LiveDot()
      ElapsedView(startedAt: startedAt, mode: mode)
      if presentation == .stepped {
        Image(systemName: "waveform", variableValue: VoiceRing.steppedLevel(level))
          .font(.footnote)
          .foregroundStyle(Palette.live)
          .accessibilityHidden(true)
      }
      if markCount > 0 {
        Label {
          Text(markCount, format: .number)
            .contentTransition(.numericText())
        } icon: {
          Image(systemName: "flag.fill")
            .symbolEffect(.bounce, options: .nonRepeating, value: markCount)
        }
        .labelStyle(.titleAndIcon)
        .font(.footnote.bold())
        .foregroundStyle(Palette.accent)
        .accessibilityLabel(Text("\(markCount) Marks"))
      }
    }
    .animation(motion.animation(.feedback), value: markCount)
    ZStack {
      VoiceRing(.level(level), tint: Palette.live, presentation: presentation)
        .frame(width: RecordControl.ring, height: RecordControl.ring)
        .animation(motion.animation(.level), value: level)
      Button(action: stop) {
        Image(systemName: "stop.fill")
          .font(.largeTitle)
          .frame(width: RecordControl.button, height: RecordControl.button)
      }
      .buttonStyle(.glassProminent)
      .buttonBorderShape(.circle)
      .tint(Palette.live)
      .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .stop)
      .accessibilityLabel("Stop")
    }
    // Mark and Pause live in the system's bottom toolbar: watchOS keeps it on
    // screen with full-size targets on every Watch size, and it never
    // competes with the ring for the middle of the screen.
    .toolbar {
      ToolbarItemGroup(placement: .bottomBar) {
        Button(action: mark) {
          Image(systemName: "flag.fill")
        }
        .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .mark)
        .accessibilityLabel("Mark")
        Spacer()
        Button(action: pause) {
          Image(systemName: "pause.fill")
        }
        .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .pause)
        .accessibilityLabel("Pause")
      }
    }
    if let templateName {
      Label(templateName, systemImage: mode.systemImage)
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        // Between Mark and Pause, which sit on the same line on a 41 mm Watch:
        // a long name is cut short instead of going behind a button.
        .padding(.horizontal, RecordControl.toolbarInset)
        .accessibilityLabel(Text("Template: \(templateName)", tableName: "Templates"))
    }
  }
}

/// A Recording that is waiting: paused by the Wearer, or interrupted by a call.
/// The same frame as recording: the state and time on top, the ring in the
/// middle, Stop in the bottom toolbar. The microphone is off, so the ring is
/// ink again, at rest around Resume.
private struct BreakView: View {
  let title: LocalizedStringKey
  let detail: LocalizedStringKey?
  let elapsed: TimeInterval
  let doubleTap: RecordingControl?
  let resume: () -> Void
  let stop: () -> Void

  var body: some View {
    HStack(spacing: Spacing.s) {
      Text(title)
      Text(ElapsedTime.text(seconds: Int(elapsed), luminanceReduced: false))
        .font(Typography.liveNumerals(.title2))
        .foregroundStyle(.secondary)
    }
    .font(.headline)
    .accessibilityElement(children: .combine)
    MicControl(
      systemImage: "mic.fill", label: LocalizedStringKey("Resume"), doubleTap: doubleTap == .resume,
      action: resume
    )
    // Stop where Mark was while recording, on the leading side, away from
    // Pause's place: pressing Pause twice never stops the Recording.
    .toolbar {
      ToolbarItemGroup(placement: .bottomBar) {
        Button(action: stop) {
          Image(systemName: "stop.fill")
        }
        .accessibilityLabel("Stop")
        .handGestureShortcut(.primaryAction, isEnabled: doubleTap == .stop)
        Spacer()
      }
    }
    if let detail {
      Text(detail)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Stop, with a way back: the same frame again, "Stopped" on top and the ring
/// draining over the Undo window around Undo; under it, where the latest
/// Recording's line will appear, the seconds left. Under Reduce Motion it
/// drains a second at a time.
private struct StoppedView: View {
  let undoUntil: Date
  let undo: () -> Void
  @Environment(\.motionPolicy) private var motion

  private var drain: UndoDrain { UndoDrain(until: undoUntil, window: RecordingModel.undoSeconds) }

  var body: some View {
    if motion.reduceMotion {
      TimelineView(.periodic(from: undoUntil.addingTimeInterval(-drain.window), by: 1)) {
        context in
        content(at: context.date)
      }
    } else {
      TimelineView(.animation) { context in
        content(at: context.date)
      }
    }
  }

  @ViewBuilder private func content(at now: Date) -> some View {
    let seconds = drain.secondsLeft(at: now)
    // As tall as the time on the recording and paused screens, so the ring
    // stays put from one screen to the next.
    ZStack {
      Text(verbatim: "0:00")
        .font(Typography.liveNumerals(.title2))
        .hidden()
      Text("Stopped")
        .font(.headline)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Stopped")
    .accessibilityValue("\(seconds) seconds to undo")
    ZStack {
      VoiceRing(
        .progress(motion.reduceMotion ? Double(seconds) / drain.window : drain.remaining(at: now)),
        tint: Palette.accent
      )
      .frame(width: RecordControl.ring, height: RecordControl.ring)
      Button(action: undo) {
        Image(systemName: "arrow.uturn.backward")
          .font(.largeTitle)
          .frame(width: RecordControl.button, height: RecordControl.button)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .accessibilityLabel("Undo")
    }
    Text("Undo in \(Text(seconds, format: .number).font(Typography.liveNumerals(.footnote)))")
      .font(.footnote)
      .foregroundStyle(.secondary)
      .contentTransition(.numericText(countsDown: true))
      .accessibilityHidden(true)
  }
}

#Preview {
  RecordView()
    .environment(
      RecordingModel(
        noteArrived: { _ in }, settingsArrived: { _ in }, promptArrived: { _ in },
        deliveryArrived: { _ in }, templateNamesArrived: { _ in },
        evidence: ClipStore(
          directory: FileManager.default.temporaryDirectory.appending(path: "Evidence")),
        evidenceChanged: { _ in }, questions: QuestionModel())
    )
    .environment(DoubleTapPreferences())
    .environment(WatchTemplates())
    .environment(WatchNotes())
}
