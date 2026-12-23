import CaptureKit
import DesignKit
import NoteKit
import SwiftUI

/// The iPhone's record screen, the Watch's told on a bigger screen (DESIGN.md,
/// iPhone Recording): the elapsed time on top; Stop in the red voice ring,
/// which swells with the microphone's level; Mark and Pause under it. After
/// Stop the ring drains over the 3-second Undo; paused or interrupted, it is
/// lime again around Resume, with Stop below. Red only while the microphone is on.
struct PhoneRecordView: View {
  @Environment(RecordingSession.self) private var model
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    VStack(spacing: Spacing.xl) {
      switch model.screen {
      case .ready:
        // The cover is going away.
        EmptyView()
      case .recording(let startedAt):
        recordingFace(.running(from: startedAt))
      case .notSaving(let elapsed):
        recordingFace(.held(at: elapsed))
      case .stopped(_, let undoUntil):
        StoppedFace(undoUntil: undoUntil) { Task { await model.undo() } }
      case .paused(let elapsed):
        BreakFace(
          title: LocalizedStringKey("Paused"), elapsed: elapsed,
          resume: { Task { await model.resume() } }, stop: { Task { await model.stop() } })
      case .interrupted(let elapsed):
        BreakFace(
          title: LocalizedStringKey("Interrupted"), elapsed: elapsed,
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
        set: { if !$0 { model.dismissEtiquette() } })
    ) {
      EtiquetteSheet(mode: model.mode) { model.acknowledgeEtiquette() }
    }
  }

  private func recordingFace(_ time: RecordingFace.Time) -> RecordingFace {
    RecordingFace(
      time: time, mode: model.mode, markCount: model.markCount, level: model.inputLevel,
      mark: { Task { await model.mark() } },
      pause: { Task { await model.pause() } },
      stop: { Task { await model.stop() } })
  }
}

/// Sizes of the record screen's central control.
private enum PhoneRecordControl {
  static let ring: CGFloat = 220
  static let button: CGFloat = 150
  static let glyph: Font = .system(size: 48, weight: .semibold)
  static let word: Font = .title.bold()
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
  enum Time: Equatable {
    case running(from: Date)
    /// The audio isn't being saved: the time stands still, without the red
    /// dot, and there is no moment to Mark.
    case held(at: TimeInterval)
  }

  let time: Time
  let mode: Mode
  let markCount: Int
  let level: Double
  let mark: () -> Void
  let pause: () -> Void
  let stop: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.motionPolicy) private var motion

  private var canMark: Bool { if case .running = time { true } else { false } }

  var body: some View {
    let presentation = LevelPresentation(reduceMotion: reduceMotion, luminanceReduced: false)
    VStack(spacing: Spacing.s) {
      HStack(spacing: Spacing.s) {
        switch time {
        case .running(let startedAt):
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
        case .held(let elapsed):
          Text(ElapsedTime.text(seconds: Int(elapsed), luminanceReduced: false))
            .font(Typography.liveNumerals(.largeTitle))
            .foregroundStyle(.secondary)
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
    MarkAndPause(canMark: canMark, mark: mark, pause: pause)
  }
}

/// Mark and Pause, side by side; at accessibility sizes one above the other,
/// full width, so no word breaks.
private struct MarkAndPause: View {
  var canMark = true
  let mark: () -> Void
  let pause: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let stacked = dynamicTypeSize.isAccessibilitySize
    let layout =
      stacked
      ? AnyLayout(VStackLayout(spacing: Spacing.m))
      : AnyLayout(HStackLayout(spacing: Spacing.l))
    layout {
      button("Mark", systemImage: "flag.fill", fills: stacked, action: mark)
        .disabled(!canMark)
      button("Pause", systemImage: "pause.fill", fills: stacked, action: pause)
    }
    .buttonStyle(.glass)
    .controlSize(.extraLarge)
  }

  private func button(
    _ title: LocalizedStringKey, systemImage: String, fills: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .frame(maxWidth: fills ? .infinity : nil)
    }
  }
}

/// A Recording that waits: paused by the Wearer, or interrupted by a call.
/// The microphone is off, so the ring is lime again, at rest around Resume.
private struct BreakFace: View {
  let title: LocalizedStringKey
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
        Image(systemName: "play.fill")
          .font(PhoneRecordControl.glyph)
          .foregroundStyle(Palette.accent)
          .frame(width: PhoneRecordControl.button, height: PhoneRecordControl.button)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .accessibilityLabel("Resume")
    }
    Spacer(minLength: 0)
    Button("Stop", systemImage: "stop.fill", action: stop)
      .buttonStyle(.glass)
      .controlSize(.extraLarge)
      .labelStyle(.titleAndIcon)
  }
}

/// Stop, with a way back: the ring drains over the Undo window around the
/// word Undo.
private struct StoppedFace: View {
  let undoUntil: Date
  let undo: () -> Void
  @Environment(\.motionPolicy) private var motion

  private var drain: UndoDrain {
    UndoDrain(until: undoUntil, window: RecordingSession.undoSeconds)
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
      // The word, not a curved arrow, which reads as Back.
      Button(action: undo) {
        Text("Undo")
          .font(PhoneRecordControl.word)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .padding(.horizontal, Spacing.m)
          .frame(width: PhoneRecordControl.button, height: PhoneRecordControl.button)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
    }
    Spacer(minLength: 0)
    // The ring is the time left; the foot only holds the place of Mark and
    // Pause, so the ring does not move.
    MarkAndPause(mark: {}, pause: {})
      .hidden()
      .accessibilityHidden(true)
  }
}

/// Over the first Recordings that may capture other people, until the
/// Wearer's Got it (here, in onboarding or on the Watch's iPhone): the
/// Wearer, not WristNote, must tell them. The Recording runs underneath, so
/// nothing is lost while it shows. Medium, or large and scrolling at
/// accessibility sizes, so the words are never cut; Close leaves it for the
/// next Recording. Opaque, so the red Stop does not glow through it.
private struct EtiquetteSheet: View {
  let mode: Mode
  let acknowledge: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.m) {
          Image(systemName: "person.2.wave.2.fill")
            .font(.largeTitle)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
          Text("Tell people you’re recording")
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
          EtiquetteText(mode: mode)
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollBounceBehavior(.basedOnSize)
      // At accessibility sizes the words scroll under the close button and
      // Got it, behind hard edges, and the bar is opaque to the screen's
      // foot, so nothing reads through or under it; otherwise they fit.
      .scrollEdgeEffectStyle(dynamicTypeSize.isAccessibilitySize ? .hard : .soft, for: .all)
      .safeAreaBar(edge: .bottom) {
        ProminentButton("Got it", action: acknowledge)
          .padding(Spacing.xl)
          .background {
            if dynamicTypeSize.isAccessibilitySize {
              Rectangle().fill(.background).ignoresSafeArea(edges: .bottom)
            }
          }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
    .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium])
    .presentationBackground(.background)
  }
}

/// Why the Wearer tells people: the start sound is named only when this
/// Recording plays it.
struct EtiquetteText: View {
  /// Nil before any Recording, in onboarding.
  let mode: Mode?

  var body: some View {
    if let mode, RecordingNotice.playsStartSound(during: mode) {
      Text(
        "Telling them is up to you. Some places require their consent. Meetings play a start sound."
      )
    } else {
      Text("Telling them is up to you. Some places require their consent.")
    }
  }
}
