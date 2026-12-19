import DesignKit
import NoteKit
import SwiftUI
import TransferKit

/// The Watch's main screen at rest, told by the voice ring (DESIGN.md): the
/// record control in an ink ring, the line that says where the latest
/// Recording is, then the Recent Notes. A system list, so its insets, row
/// platters and scroll edge come from watchOS.
struct HomeView: View {
  @Environment(RecordingModel.self) private var model
  @Environment(WatchNotes.self) private var notes

  var body: some View {
    List {
      Section {
        RingControl(tint: Palette.accent) {
          MicButton { Task { await model.start() } }
        }
        .listRowBackground(Color.clear)
        // Right under the ring, where the latest Recording is: the Wearer
        // never wonders whether it was saved. Before the first Note, the
        // same line says where Notes will be.
        if let sync = model.sync {
          LatestRecordingLine(progress: sync)
            .listRowBackground(Color.clear)
        } else if notes.recent.isEmpty {
          Text("Your Notes appear below after you stop.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        RecordingMessages()
          .listRowBackground(Color.clear)
      }
      RecentNotesSection()
    }
    .scrollEdgeEffectStyle(.soft, for: .top)
    #if DEBUG
      .defaultScrollAnchor(FixtureNotes.scrollsToRecent ? .bottom : .top)
    #endif
    .watchBackdrop(.home)
  }
}

/// The Recording while it is open (recording, paused, interrupted) and in its
/// Undo window: one frame for all of them. The state and time on top, the
/// ring in the middle sized to what is left between the bars, the bottom
/// toolbar under it. Nothing scrolls.
///
/// Double Tap presses exactly one control per screen: the one the Wearer's
/// setting names for what the screen is showing. While a Recording is open and
/// no control is named, Double Tap does nothing.
struct SessionView: View {
  @Environment(RecordingModel.self) private var model
  @Environment(DoubleTapPreferences.self) private var preferences
  @Environment(WatchTemplates.self) private var templates
  @Environment(\.motionPolicy) private var motion
  @Environment(\.watchStyle) private var style

  var body: some View {
    screen
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .scenePadding(.horizontal)
      .safeAreaPadding(.bottom, style.toolbarOverhang)
      // One screen that never scrolls, so the ring never slides under the
      // toolbar: text grows up to the largest standard size, like Workout's
      // metrics. Every other screen follows the Wearer's size all the way.
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .animation(motion.animation(.state), value: model.screen)
      .watchBackdrop(scene)
  }

  @ViewBuilder private var screen: some View {
    let doubleTap = preferences.settings.recording.control(during: model.screen.activity)
    Group {
      switch model.screen {
      case .ready:
        EmptyView()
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
    }
  }

  private var scene: WatchScene {
    switch model.screen {
    case .ready: .home
    case .recording: .recording
    case .stopped: .undo
    case .paused, .interrupted: .paused
    }
  }
}

/// What the Recorder has to say about the Recording that just ended, and a
/// problem with it.
private struct RecordingMessages: View {
  @Environment(RecordingModel.self) private var model

  var body: some View {
    if let notice = model.notice {
      Text(notice)
        .font(.footnote)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
    if let problem = model.problem {
      ProblemLabel(problem)
        .font(.footnote)
    }
  }
}

/// Shown once, the first time a Recording starts that may capture other
/// people: the Wearer, not WristNote, must tell them.
struct EtiquetteSheet: View {
  let acknowledge: () -> Void

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Spacing.s) {
          Image(systemName: "person.2.wave.2.fill")
            .font(.title2)
            .foregroundStyle(Palette.accent)
            .accessibilityHidden(true)
          Text("Tell people you're recording")
            .font(.headline)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
          Text(
            "It's up to you to tell the people you record, and in some places the law requires their consent. Meetings play a short sound when they start."
          )
          .font(.footnote)
          Button("Got it", action: acknowledge)
            .buttonStyle(.glassProminent)
            .tint(Palette.accentFill)
        }
        .scenePadding(.horizontal)
      }
      // Opaque, so the recording screen's red does not glow through.
      .watchBackdrop(.neutral)
    }
  }
}

/// The Watch's settings, off the main screen: the Watch style and the meeting
/// start sound.
struct WatchSettingsView: View {
  var body: some View {
    NavigationStack {
      List {
        StylePicker()
        Section {
          StartSoundToggle()
        }
      }
      .navigationTitle("Settings")
      // Opaque, so the Home ring does not show blurred behind the list.
      .watchBackdrop(.neutral)
    }
  }
}

/// The Watch styles, each with a small live preview, the way a watch face is
/// chosen. The choice stays on the Watch.
private struct StylePicker: View {
  @AppStorage(WatchStyle.defaultsKey) private var selection = WatchStyle.default

  var body: some View {
    Section {
      ForEach(WatchStyle.allCases) { style in
        Button {
          selection = style
        } label: {
          // The preview sits beside the name while the name fits on one
          // line; otherwise it goes above, so the name keeps the row's width
          // and no word breaks.
          ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.s) {
              StylePreview()
              name(of: style).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
              StylePreview()
              name(of: style)
            }
          }
          .environment(\.watchStyle, style)
        }
        .accessibilityAddTraits(selection == style ? .isSelected : [])
      }
    } header: {
      Text("Style")
    }
  }

  private func name(of style: WatchStyle) -> some View {
    HStack(spacing: Spacing.s) {
      Text(style.name())
        .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "checkmark")
        .foregroundStyle(Palette.accent)
        .opacity(selection == style ? 1 : 0)
        .accessibilityHidden(true)
    }
  }
}

/// A style in miniature: its Home background, ring and record glyph.
private struct StylePreview: View {
  @Environment(\.watchStyle) private var style
  @ScaledMetric(relativeTo: .body) private var width: CGFloat = 34

  var body: some View {
    ZStack {
      WatchBackdrop(.home)
      VoiceRing(
        .level(0), tint: Palette.accent, presentation: .resting,
        lineWidth: style.ring.lineWidth / 2
      )
      .padding(width * (style == .bigNumbers ? 0.2 : 0.14))
      Image(systemName: "mic.fill")
        .font(.system(size: width * (style == .bigNumbers ? 0.34 : 0.28)))
        .foregroundStyle(Palette.accent)
    }
    .frame(width: width, height: width * 1.2)
    .clipShape(.rect(cornerRadius: width * 0.28))
    .overlay {
      RoundedRectangle(cornerRadius: width * 0.28).strokeBorder(.tertiary, lineWidth: 1)
    }
    .accessibilityHidden(true)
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
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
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
        }
      }
    } else {
      NavigationLink(value: note) {
        Label {
          Text(note.status.title(for: note.title, mode: note.mode, recordedAt: note.recordedAt))
            .foregroundStyle(.primary)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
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

/// The voice ring around the screen's one central control, as large as the
/// style's ring allows in the space it is given. The control fills the ring
/// but for a hairline, so the whole ring is the target.
private struct RingControl<Control: View>: View {
  let ring: VoiceRing.Content
  let tint: AnyShapeStyle
  let presentation: LevelPresentation
  let control: () -> Control
  @Environment(\.watchStyle) private var style

  init(
    _ ring: VoiceRing.Content = .level(0), tint: some ShapeStyle,
    presentation: LevelPresentation = .resting, @ViewBuilder control: @escaping () -> Control
  ) {
    self.ring = ring
    self.tint = AnyShapeStyle(tint)
    self.presentation = presentation
    self.control = control
  }

  var body: some View {
    GeometryReader { proxy in
      let diameter = min(proxy.size.width, proxy.size.height)
      ZStack {
        VoiceRing(ring, tint: tint, presentation: presentation, lineWidth: style.ring.lineWidth)
        control()
          .environment(\.ringControlDiameter, style.ring.controlDiameter(inRing: diameter))
      }
      .frame(width: diameter, height: diameter)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(maxWidth: style.ring.diameter, maxHeight: style.ring.diameter)
    .aspectRatio(1, contentMode: .fit)
    .frame(maxWidth: .infinity)
  }
}

extension EnvironmentValues {
  /// The size of the label inside the ring's central control.
  @Entry var ringControlDiameter: CGFloat = 64
}

/// A circular control in the ring: a glyph, and under it a word when the
/// glyph alone would not say what it does.
private struct RingButton: View {
  enum Fill {
    /// Neutral glass: the microphone is off.
    case glass
    /// A colour fill.
    case prominent(AnyShapeStyle)
  }

  let systemImage: String
  let label: LocalizedStringKey
  var word: LocalizedStringKey?
  var glyph: AnyShapeStyle = AnyShapeStyle(.primary)
  let fill: Fill
  var doubleTap = false
  let action: () -> Void
  @Environment(\.ringControlDiameter) private var diameter

  var body: some View {
    // Glyphs are sized to the drawn button, not to the text size: a glyph
    // that grew with Dynamic Type would overflow a small ring's button.
    let face = WatchStyle.RingStyle.controlFace(label: diameter)
    let button = Button(action: action) {
      // The word shows where it fits whole; in a small ring (a small Watch,
      // a large text size) the glyph stands alone and VoiceOver still reads
      // the label.
      ViewThatFits {
        if let word {
          VStack(spacing: 0) {
            Image(systemName: systemImage)
              .font(.system(size: face * 0.3))
            Text(word)
              .font(.caption2.weight(.semibold))
              .fixedSize()
          }
          .foregroundStyle(glyph)
        }
        Image(systemName: systemImage)
          .font(.system(size: face * 0.45))
          .foregroundStyle(glyph)
      }
      .frame(width: diameter, height: diameter)
    }
    .buttonBorderShape(.circle)
    .handGestureShortcut(.primaryAction, isEnabled: doubleTap)
    .accessibilityLabel(Text(label))
    switch fill {
    case .glass:
      button.buttonStyle(.glass)
    case .prominent(let tint):
      button.buttonStyle(.glassProminent).tint(tint)
    }
  }
}

/// Record: a microphone on neutral glass, the place the Wearer's voice will
/// go; ink where the style keeps colour for controls, white on a State wash,
/// which is ink already. Red appears only once the microphone is on.
private struct MicButton: View {
  let action: () -> Void
  @Environment(\.watchStyle) private var style
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let washed = style.wash(for: .home, increasedContrast: contrast == .increased) != nil
    RingButton(
      systemImage: "mic.fill", label: LocalizedStringKey("Record"),
      glyph: washed ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.accent), fill: .glass,
      action: action)
  }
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

/// Seconds since `startedAt`, at the style's display size in rounded
/// numerals; whole minutes in Always On.
private struct ElapsedView: View {
  let startedAt: Date
  var mode = Mode.auto
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @Environment(\.motionPolicy) private var motion
  @Environment(\.watchStyle) private var style

  var body: some View {
    TimelineView(.periodic(from: startedAt, by: 1)) { context in
      let seconds = Int(context.date.timeIntervalSince(startedAt))
      Text(ElapsedTime.text(seconds: seconds, luminanceReduced: isLuminanceReduced))
        .font(Typography.liveNumerals(style.type.elapsed))
        // A number does not wrap: an hour-long time at a large size shrinks
        // to the line instead of being cut short.
        .lineLimit(1)
        .minimumScaleFactor(0.5)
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

/// The line over the ring: its parts side by side, or stacked when a long
/// word (Vietnamese), a long time or a large text size would cross the
/// screen's margin.
private struct FittingLine<Content: View>: View {
  var alignment = VerticalAlignment.center
  let spacing: CGFloat
  @ViewBuilder let content: () -> Content

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: alignment, spacing: spacing, content: content)
      VStack(spacing: Spacing.xxs, content: content)
    }
  }
}

/// The bottom toolbar of an open Recording, at the style's control size.
private struct SessionToolbar: ViewModifier {
  let leading: (systemImage: String, label: LocalizedStringKey, doubleTap: Bool, action: () -> Void)
  let trailing:
    (systemImage: String, label: LocalizedStringKey, doubleTap: Bool, action: () -> Void)?
  @Environment(\.watchStyle) private var style

  func body(content: Content) -> some View {
    content.toolbar {
      ToolbarItemGroup(placement: .bottomBar) {
        button(leading)
        Spacer()
        if let trailing { button(trailing) }
      }
    }
  }

  private func button(
    _ item: (systemImage: String, label: LocalizedStringKey, doubleTap: Bool, action: () -> Void)
  ) -> some View {
    Button(action: item.action) {
      Image(systemName: item.systemImage)
    }
    .controlSize(style.controlSize)
    .handGestureShortcut(.primaryAction, isEnabled: item.doubleTap)
    .accessibilityLabel(Text(item.label))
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
    VStack(spacing: Spacing.s) {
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
      RingControl(.level(level), tint: Palette.live, presentation: presentation) {
        RingButton(
          systemImage: "stop.fill", label: LocalizedStringKey("Stop"),
          fill: .prominent(AnyShapeStyle(Palette.live)),
          doubleTap: doubleTap == .stop, action: stop)
      }
      .animation(motion.animation(.level), value: level)
      if let templateName {
        Label(templateName, systemImage: mode.systemImage)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .accessibilityLabel(Text("Template: \(templateName)", tableName: "Templates"))
      }
    }
    // Mark and Pause live in the system's bottom toolbar: watchOS keeps it on
    // screen with full-size targets on every Watch size, and the ring sits
    // above it, never under it.
    .modifier(
      SessionToolbar(
        leading: ("flag.fill", LocalizedStringKey("Mark"), doubleTap == .mark, mark),
        trailing: ("pause.fill", LocalizedStringKey("Pause"), doubleTap == .pause, pause)))
  }
}

/// A Recording that is waiting: paused by the Wearer, or interrupted by a call.
/// The same frame as recording: the state and time on top, the ring in the
/// middle, Stop in the bottom toolbar. The microphone is off, so the ring is
/// ink again, at rest around Resume, which is an ink fill with its own glyph
/// and word: it carries on this Recording, where Record starts a new one.
private struct BreakView: View {
  let title: LocalizedStringKey
  let detail: LocalizedStringKey?
  let elapsed: TimeInterval
  let doubleTap: RecordingControl?
  let resume: () -> Void
  let stop: () -> Void
  @Environment(\.watchStyle) private var style

  var body: some View {
    VStack(spacing: Spacing.s) {
      // The time is not running, so it is no larger than the state word;
      // the two stack when a long word or a large size would cross the margin.
      FittingLine(alignment: .firstTextBaseline, spacing: Spacing.s) {
        Text(title)
          .font(.system(style.type.state).weight(.semibold))
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        Text(ElapsedTime.text(seconds: Int(elapsed), luminanceReduced: false))
          .font(Typography.liveNumerals(style.type.state))
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine)
      RingControl(tint: Palette.accent) {
        RingButton(
          systemImage: "play.fill", label: LocalizedStringKey("Resume"),
          word: LocalizedStringKey("Resume"), fill: .prominent(AnyShapeStyle(Palette.accentFill)),
          doubleTap: doubleTap == .resume, action: resume)
      }
      if let detail {
        Text(detail)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    // Stop where Mark was while recording, on the leading side, away from
    // Pause's place: pressing Pause twice never stops the Recording.
    .modifier(
      SessionToolbar(
        leading: ("stop.fill", LocalizedStringKey("Stop"), doubleTap == .stop, stop),
        trailing: nil))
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
  @Environment(\.watchStyle) private var style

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

  private func content(at now: Date) -> some View {
    let seconds = drain.secondsLeft(at: now)
    return VStack(spacing: Spacing.s) {
      // As tall as the time on the recording screen, so the ring stays put
      // from one screen to the next.
      ZStack {
        Text(verbatim: "0:00")
          .font(Typography.liveNumerals(style.type.elapsed))
          .hidden()
        Text("Stopped")
          .multilineTextAlignment(.center)
          .font(.system(style.type.state).weight(.semibold))
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Stopped")
      .accessibilityValue("\(seconds) seconds to undo")
      RingControl(
        .progress(motion.reduceMotion ? Double(seconds) / drain.window : drain.remaining(at: now)),
        tint: Palette.accent
      ) {
        RingButton(
          systemImage: "arrow.uturn.backward", label: LocalizedStringKey("Undo"), fill: .glass,
          action: undo)
      }
      Text("Undo in \(Text(seconds, format: .number).font(Typography.liveNumerals(.footnote)))")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .contentTransition(.numericText(countsDown: true))
        .accessibilityHidden(true)
    }
  }
}

#Preview {
  NavigationStack {
    HomeView()
  }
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
