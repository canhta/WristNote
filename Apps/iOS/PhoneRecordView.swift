import DesignKit
import NoteKit
import SwiftUI

/// The iPhone's record screen, the Watch's told on a bigger screen (DESIGN.md,
/// iPhone Recording): the elapsed time on top; Stop in the red voice ring,
/// which swells with the microphone's level; Mark and Pause under it. After
/// Stop the ring drains over the 3-second Undo; paused or interrupted, it is
/// ink again around Resume, with Stop below. Red only while the microphone is on.
struct PhoneRecordView: View {
  @Environment(PhoneRecordingModel.self) private var model
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    VStack(spacing: Spacing.xl) {
      switch model.screen {
      case .ready:
        // The cover is going away.
        EmptyView()
      case .recording(let startedAt):
        RecordingFace(
          startedAt: startedAt, mode: model.mode, markCount: model.markCount,
          level: model.inputLevel,
          mark: { Task { await model.mark() } },
          pause: { Task { await model.pause() } },
          stop: { Task { await model.stop() } })
      case .stopped(_, let undoUntil):
        StoppedFace(undoUntil: undoUntil) { Task { await model.undo() } }
      case .paused(let elapsed):
        BreakFace(
          title: LocalizedStringKey("Paused"), detail: nil, elapsed: elapsed,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      case .interrupted(let elapsed):
        BreakFace(
          title: LocalizedStringKey("Interrupted"),
          detail: LocalizedStringKey("Tap Resume to carry on."), elapsed: elapsed,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      }
      if let problem = model.problem {
        ProblemLabel(problem)
          .font(.footnote)
      }
    }
    .padding(Spacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(.systemGroupedBackground))
    .animation(motion.animation(.state), value: model.screen)
    .sheet(
      isPresented: Binding(
        get: { model.explainsEtiquette },
        set: { if !$0 { model.acknowledgeEtiquette() } })
    ) {
      EtiquetteSheet { model.acknowledgeEtiquette() }
        .presentationDetents([.medium])
    }
  }
}

/// Sizes of the record screen's central control.
private enum PhoneRecordControl {
  static let ring: CGFloat = 220
  static let button: CGFloat = 150
  static let glyph: Font = .system(size: 48, weight: .semibold)
}

/// The red dot that says the microphone is on. Steady: the iPhone has
/// nothing that loops (DESIGN.md, Motion).
private struct LiveDot: View {
  var body: some View {
    Image(systemName: "circle.fill")
      .font(.footnote)
      .foregroundStyle(Palette.live)
      .accessibilityHidden(true)
  }
}

private struct RecordingFace: View {
  let startedAt: Date
  let mode: Mode
  let markCount: Int
  let level: Double
  let mark: () -> Void
  let pause: () -> Void
  let stop: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    let presentation = LevelPresentation(reduceMotion: reduceMotion, luminanceReduced: false)
    VStack(spacing: Spacing.s) {
      HStack(spacing: Spacing.s) {
        LiveDot()
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
          let seconds = Int(context.date.timeIntervalSince(startedAt))
          Text(ElapsedTime.text(seconds: seconds, luminanceReduced: false))
            .font(Typography.liveNumerals(.largeTitle))
            .contentTransition(.numericText())
            .animation(motion.animation(.feedback), value: seconds)
            .accessibilityLabel(
              mode.wearerName().map { Text("Recording a \($0)") } ?? Text("Recording")
            )
            .accessibilityValue(
              Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds])))
        }
        if presentation == .stepped {
          Image(systemName: "waveform", variableValue: VoiceRing.steppedLevel(level))
            .foregroundStyle(Palette.live)
            .accessibilityHidden(true)
        }
      }
      HStack(spacing: Spacing.m) {
        if let name = mode.wearerName() {
          Label(name, systemImage: mode.systemImage)
        }
        if markCount > 0 {
          Label {
            Text(markCount, format: .number)
              .contentTransition(.numericText())
          } icon: {
            Image(systemName: "flag.fill")
              .symbolEffect(.bounce, options: .nonRepeating, value: markCount)
          }
          .foregroundStyle(Palette.accent)
          .accessibilityLabel(Text("\(markCount) Marks"))
        }
      }
      .labelStyle(.tight)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      .animation(motion.animation(.feedback), value: markCount)
    }
    Spacer(minLength: 0)
    ZStack {
      VoiceRing(.level(level), tint: Palette.live, presentation: presentation)
        .frame(width: PhoneRecordControl.ring, height: PhoneRecordControl.ring)
        .animation(motion.animation(.level), value: level)
      Button(action: stop) {
        Image(systemName: "stop.fill")
          .font(PhoneRecordControl.glyph)
          .frame(width: PhoneRecordControl.button, height: PhoneRecordControl.button)
      }
      .buttonStyle(.glassProminent)
      .buttonBorderShape(.circle)
      .tint(Palette.live)
      .accessibilityLabel("Stop")
    }
    Spacer(minLength: 0)
    HStack(spacing: Spacing.l) {
      Button("Mark", systemImage: "flag.fill", action: mark)
      Button("Pause", systemImage: "pause.fill", action: pause)
    }
    .buttonStyle(.glass)
    .controlSize(.extraLarge)
    .labelStyle(.titleAndIcon)
  }
}

/// A Recording that waits: paused by the Wearer, or interrupted by a call.
/// The microphone is off, so the ring is ink again, at rest around Resume.
private struct BreakFace: View {
  let title: LocalizedStringKey
  let detail: LocalizedStringKey?
  let elapsed: TimeInterval
  let resume: () -> Void
  let stop: () -> Void

  var body: some View {
    VStack(spacing: Spacing.s) {
      Text(ElapsedTime.text(seconds: Int(elapsed), luminanceReduced: false))
        .font(Typography.liveNumerals(.largeTitle))
        .foregroundStyle(.secondary)
      Text(title)
        .font(.headline)
    }
    .accessibilityElement(children: .combine)
    Spacer(minLength: 0)
    ZStack {
      VoiceRing(.level(0), tint: Palette.accent, presentation: .resting)
        .frame(width: PhoneRecordControl.ring, height: PhoneRecordControl.ring)
      Button(action: resume) {
        Image(systemName: "mic.fill")
          .font(PhoneRecordControl.glyph)
          .foregroundStyle(Palette.accent)
          .frame(width: PhoneRecordControl.button, height: PhoneRecordControl.button)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .accessibilityLabel("Resume")
    }
    if let detail {
      Text(detail)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    Spacer(minLength: 0)
    Button("Stop", systemImage: "stop.fill", action: stop)
      .buttonStyle(.glass)
      .controlSize(.extraLarge)
      .labelStyle(.titleAndIcon)
  }
}

/// Stop, with a way back: the ring drains over the Undo window around Undo.
private struct StoppedFace: View {
  let undoUntil: Date
  let undo: () -> Void
  @Environment(\.motionPolicy) private var motion

  private var drain: UndoDrain {
    UndoDrain(until: undoUntil, window: PhoneRecordingModel.undoSeconds)
  }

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
    VStack(spacing: Spacing.s) {
      Text(verbatim: "0:00")
        .font(Typography.liveNumerals(.largeTitle))
        .hidden()
      Text("Stopped")
        .font(.headline)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Stopped")
    .accessibilityValue("\(seconds) seconds to undo")
    Spacer(minLength: 0)
    ZStack {
      VoiceRing(
        .progress(motion.reduceMotion ? Double(seconds) / drain.window : drain.remaining(at: now)),
        tint: Palette.accent
      )
      .frame(width: PhoneRecordControl.ring, height: PhoneRecordControl.ring)
      Button(action: undo) {
        Image(systemName: "arrow.uturn.backward")
          .font(PhoneRecordControl.glyph)
          .frame(width: PhoneRecordControl.button, height: PhoneRecordControl.button)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .accessibilityLabel("Undo")
    }
    Spacer(minLength: 0)
    Text("Undo in \(Text(seconds, format: .number).font(Typography.liveNumerals(.body)))")
      .font(.body)
      .foregroundStyle(.secondary)
      .contentTransition(.numericText(countsDown: true))
      .accessibilityHidden(true)
  }
}

/// Shown once, the first time a Recording starts that may capture other
/// people: the Wearer, not WristNote, must tell them.
private struct EtiquetteSheet: View {
  let acknowledge: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Image(systemName: "person.2.wave.2.fill")
        .font(.largeTitle)
        .foregroundStyle(Palette.accent)
        .accessibilityHidden(true)
      Text("Tell people you're recording")
        .font(.title2.bold())
        .accessibilityAddTraits(.isHeader)
      Text(
        "It's up to you to tell the people you record, and in some places the law requires their consent. Meetings play a short sound when they start."
      )
      Spacer(minLength: 0)
    }
    .padding(Spacing.xl)
    .frame(maxWidth: .infinity, alignment: .leading)
    .safeAreaBar(edge: .bottom) {
      Button(action: acknowledge) {
        Text("Got it")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.glassProminent)
      .controlSize(.large)
      .tint(Palette.accentFill)
      .padding(Spacing.xl)
    }
  }
}
