import CaptureKit
import DesignKit
import NoteKit
import SwiftUI
import TransferKit

/// The Watch's main screen, in every state of a Recording (DESIGN.md, Watch):
/// one record stage that never changes its frame. Its header slot (the time),
/// the voice ring with its one control, and its foot (the controls in the
/// bottom corners and a line between them) are the same views in ready,
/// recording, paused, interrupted and stopped; only what is in them changes,
/// in place and animated, so the ring keeps one centre and one diameter.
///
/// At rest the header slot says where the latest Recording is, and the stage
/// is the top of a scroll view: under it, where the foot's controls appear
/// once recording, the Recent Notes peek in and scroll up. While a Recording
/// is open or being undone the scroll view holds the stage alone and does
/// not scroll.
///
/// Double Tap presses exactly one control per screen: the one the Wearer's
/// setting names for what the screen is showing. While a Recording is open and
/// no control is named, Double Tap does nothing.
struct RecordScreen: View {
  @Environment(RecordingSession.self) private var model
  @Environment(DoubleTapPreferences.self) private var preferences
  @Environment(WatchNotes.self) private var notes
  @Environment(\.motionPolicy) private var motion
  /// The foot's height, measured: the stage takes what is left above it.
  @State private var footHeight: CGFloat = 0
  /// Whether the rows under the stage (Recent) are there, and whether the
  /// foot's controls may show: never both, so text never sits under a
  /// control. Recent goes at once when a Recording opens and the controls
  /// fade in; back at rest the controls fade out first, then Recent fades in.
  @State private var showsRecent = true
  @State private var showsFoot = false
  /// Whether Recent is scrolled into view.
  @State private var isScrolled = false

  private static let stageID = "stage"

  var body: some View {
    let doubleTap = preferences.settings.recording.control(during: model.screen.activity)
    let isReady = model.screen == .ready
    GeometryReader { proxy in
      ScrollViewReader { scroller in
        // A scroll view, not a list: in a list cell the stage would sometimes
        // take a change of the screen without its animation.
        ScrollView {
          VStack(spacing: Spacing.s) {
            RecordStage(doubleTap: doubleTap)
              .frame(height: max(proxy.size.height - footHeight, 0))
              .id(Self.stageID)
            if showsRecent {
              RecordingMessages()
              RecentNotes()
            }
          }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDisabled(!isReady)
        .onScrollGeometryChange(for: Bool.self) { geometry in
          geometry.contentOffset.y + geometry.contentInsets.top > 1
        } action: { _, scrolled in
          isScrolled = scrolled
        }
        .onAppear {
          showsRecent = isReady
          showsFoot = !isReady
        }
        .onChange(of: isReady) {
          if isReady {
            withAnimation(motion.animation(.state), completionCriteria: .logicallyComplete) {
              showsFoot = false
            } completion: {
              withAnimation(motion.animation(.state)) { showsRecent = true }
            }
          } else if isScrolled {
            // A Recording started from elsewhere (a Control, Siri, Double
            // Tap) while Recent was in view: the stage scrolls back first.
            withAnimation(motion.animation(.state), completionCriteria: .logicallyComplete) {
              scroller.scrollTo(Self.stageID, anchor: .top)
            } completion: {
              openFoot()
            }
          } else {
            openFoot()
          }
        }
        #if DEBUG
          .task {
            if FixtureNotes.scrollsToRecent, let last = notes.recent.last {
              scroller.scrollTo(last.id, anchor: .bottom)
            }
          }
        #endif
      }
    }
    .overlay(alignment: .bottom) {
      StageFoot(doubleTap: doubleTap, isRevealed: showsFoot)
        .animation(motion.animation(.state), value: model.screen)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          footHeight = $0
        }
    }
    // Drawn inside the container background, which does not animate a
    // change of its content, so the backdrop animates its own colours.
    .containerBackground(for: .navigation) { StageBackdrop() }
  }

  /// Recent goes at once, then the foot's controls fade in. Nothing over the
  /// list animates a change of the screen, so Recent leaves without a fade.
  /// (No transaction that disables animations: one made while the screen
  /// changes would take that change's animations with it.)
  private func openFoot() {
    showsRecent = false
    withAnimation(motion.animation(.state)) { showsFoot = true }
  }
}

/// The Wearer's style behind the record screen, fading from one state's
/// colour to the next.
private struct StageBackdrop: View {
  @Environment(RecordingSession.self) private var model
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    WatchBackdrop(scene)
      .animation(motion.animation(.state), value: model.screen)
  }

  private var scene: WatchScene {
    switch model.screen {
    case .ready: .home
    case .recording, .notSaving: .recording
    case .stopped: .undo
    case .paused, .interrupted: .paused
    }
  }
}

/// The header slot and the ring, in the space above the foot.
private struct RecordStage: View {
  let doubleTap: RecordingControl?
  @Environment(RecordingSession.self) private var model
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    VStack(spacing: Spacing.s) {
      StageHeader()
      StageRing(doubleTap: doubleTap)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .scenePadding(.horizontal)
    // The stage never scrolls, so the ring never slides under the foot: its
    // text grows up to the largest standard size, like Workout's metrics.
    // Every other screen follows the Wearer's size all the way.
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    // The stage, the foot and the backdrop each animate a change of the
    // screen; the scroll view around them does not, so Recent comes and goes
    // on RecordScreen's terms.
    .animation(motion.animation(.state), value: model.screen)
    .animation(motion.animation(.state), value: model.problem)
  }
}

/// Over the ring: the state and time while a Recording is open, and at rest
/// where the latest Recording is. One slot as tall as the running time or two
/// lines of the latest Recording's line, whichever is taller, in every state,
/// so nothing under it moves when what it says changes.
private struct StageHeader: View {
  @Environment(RecordingSession.self) private var model
  @Environment(RecordingSync.self) private var sync
  @Environment(\.watchStyle) private var style

  var body: some View {
    ZStack {
      Text(verbatim: "0:00")
        .font(Typography.liveNumerals(style.type.elapsed))
      Text(verbatim: "0\n0")
        .font(.footnote)
    }
    .hidden()
    .accessibilityHidden(true)
    .frame(maxWidth: .infinity)
    .overlay { content }
  }

  @ViewBuilder private var content: some View {
    switch model.screen {
    case .ready:
      // The Wearer never wonders whether the last Recording was saved.
      if let latest = sync.latest {
        LatestRecordingLine(progress: latest)
          .transition(.opacity)
      }
    case .recording(let startedAt):
      RecordingHeader(startedAt: startedAt)
        .transition(.opacity)
    case .notSaving:
      // In place of the red dot and the running time, which would say the
      // audio is being kept.
      problem
    case .paused(let elapsed):
      // Why Resume did not work takes the state's place; the foot still
      // offers Resume and Stop.
      if model.problem == nil {
        BreakHeader(title: LocalizedStringKey("Paused"), elapsed: elapsed)
          .transition(.opacity)
      } else {
        problem
      }
    case .interrupted(let elapsed):
      if model.problem == nil {
        BreakHeader(title: LocalizedStringKey("Interrupted"), elapsed: elapsed)
          .transition(.opacity)
      } else {
        problem
      }
    case .stopped(_, let undoUntil):
      StoppedHeader(undoUntil: undoUntil)
        .transition(.opacity)
    }
  }

  @ViewBuilder private var problem: some View {
    if let problem = model.problem {
      ProblemLabel(problem)
        .font(.footnote)
        .minimumScaleFactor(0.8)
        .transition(.opacity)
    }
  }
}

/// The red dot, the running time, the level in steps under Reduce Motion,
/// and the Marks so far.
private struct RecordingHeader: View {
  let startedAt: Date
  @Environment(RecordingSession.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    HStack(spacing: Spacing.xs) {
      LiveDot()
      ElapsedView(startedAt: startedAt, mode: model.mode)
      if LevelPresentation(reduceMotion: reduceMotion, luminanceReduced: isLuminanceReduced)
        == .stepped
      {
        Image(systemName: "waveform", variableValue: VoiceRing.steppedLevel(model.inputLevel))
          .font(.footnote)
          .foregroundStyle(Palette.live)
          .accessibilityHidden(true)
      }
      if model.markCount > 0 {
        Label {
          Text(model.markCount, format: .number)
            .contentTransition(.numericText())
        } icon: {
          Image(systemName: "flag.fill")
            .symbolEffect(.bounce, options: .nonRepeating, value: model.markCount)
        }
        .labelStyle(.titleAndIcon)
        .font(.footnote.bold())
        .foregroundStyle(Palette.accent)
        .accessibilityLabel(Text("\(model.markCount) Marks"))
      }
    }
    .animation(motion.animation(.feedback), value: model.markCount)
  }
}

/// Paused or interrupted: the state word and the time it stopped at, on one
/// line no taller than the running time; the word alone where both do not fit.
private struct BreakHeader: View {
  let title: LocalizedStringKey
  let elapsed: TimeInterval
  @Environment(\.watchStyle) private var style

  var body: some View {
    let word = Text(title)
      .font(.system(style.type.state).weight(.semibold))
      .lineLimit(1)
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
        word
        Text(ElapsedTime.text(seconds: Int(elapsed), luminanceReduced: false))
          .font(Typography.liveNumerals(style.type.state))
          .foregroundStyle(.secondary)
      }
      word.minimumScaleFactor(0.7)
    }
    .accessibilityElement(children: .combine)
  }
}

/// After Stop: "Stopped", and for VoiceOver the seconds left to undo.
private struct StoppedHeader: View {
  let undoUntil: Date
  @Environment(\.watchStyle) private var style

  var body: some View {
    let drain = UndoDrain(until: undoUntil, window: RecordingSession.undoSeconds)
    TimelineView(.periodic(from: undoUntil.addingTimeInterval(-drain.window), by: 1)) { context in
      Text("Stopped")
        .font(.system(style.type.state).weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityLabel("Stopped")
        .accessibilityValue("\(drain.secondsLeft(at: context.date)) seconds to undo")
    }
  }
}

/// What the Recorder has to say about the Recording that just ended, and a
/// problem with it.
private struct RecordingMessages: View {
  @Environment(RecordingSession.self) private var model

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

/// Over the first Recordings that may capture other people, until the
/// Wearer's Got it (here or on the iPhone): the Wearer, not WristNote, must
/// tell them. The Recording runs underneath, so nothing is lost while it
/// shows; closing it leaves it for the next Recording. Got it waits in the
/// bottom toolbar, in reach at every size, and the words alone fill the
/// screen above it: no glyph, so they fit at the default size. The toolbar
/// floats over the words, so they end its height above the screen's foot
/// and every line scrolls clear of it.
struct EtiquetteSheet: View {
  let mode: Mode
  let acknowledge: () -> Void
  /// The height of Got it, which the words keep clear of.
  @State private var buttonHeight: CGFloat = 0

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.s) {
          Text("Tell people you’re recording")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
          Group {
            if RecordingNotice.playsStartSound(during: mode) {
              Text(
                "Telling them is up to you. Some places require their consent. Meetings play a start sound."
              )
            } else {
              Text("Telling them is up to you. Some places require their consent.")
            }
          }
          .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scenePadding(.horizontal)
      }
      .contentMargins(.bottom, buttonHeight, for: .scrollContent)
      .toolbar {
        ToolbarItem(placement: .bottomBar) {
          Button(action: acknowledge) {
            Text("Got it").foregroundStyle(Palette.onAccent)
          }
          .buttonStyle(.glassProminent)
          .tint(Palette.accentFill)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            buttonHeight = $0
          }
        }
      }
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
          // The preview always leads; the name wraps beside it.
          HStack(spacing: Spacing.s) {
            StylePreview()
              .environment(\.watchStyle, style)
            Text(style.name())
              .frame(maxWidth: .infinity, alignment: .leading)
            if selection == style {
              Image(systemName: "checkmark")
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            }
          }
        }
        .accessibilityAddTraits(selection == style ? .isSelected : [])
      }
    } header: {
      Text("Style")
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

/// Where the latest Recording is, in the stage's header slot at rest: the
/// voice ring filling as its Chunks reach the iPhone, "Sent to iPhone", then
/// the Note's own state as the iPhone reports it, and its title once it is
/// ready, which opens it. A failed Note says its Recording is safe. At most
/// two lines, so it never outgrows the slot; each step fades into the next.
private struct LatestRecordingLine: View {
  let progress: SyncProgress
  @Environment(WatchNotes.self) private var notes
  @Environment(\.motionPolicy) private var motion

  private enum Step: Equatable {
    case sending(delivered: Bool)
    case sent
    case note(NoteStatus)
  }

  private var note: WatchNote? { notes.recent.first { $0.noteID == progress.noteID } }

  private var step: Step {
    if let note { return .note(note.status) }
    return progress.isComplete ? .sent : .sending(delivered: progress.deliveredChunks > 0)
  }

  var body: some View {
    Group {
      if let note {
        noteLine(note)
          .transition(.opacity)
      } else if progress.isComplete {
        HStack(spacing: Spacing.xs) {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Palette.accent)
            .transition(.symbolEffect(.drawOn))
          Text("Sent to iPhone")
        }
        .transition(.opacity)
      } else {
        HStack(spacing: Spacing.s) {
          // Until the iPhone has acknowledged a Chunk there is no progress to
          // show, and an empty ring reads as nothing happening. A symbol, not
          // a ProgressView: it draws in the same frame as the words.
          Group {
            if progress.deliveredChunks == 0 {
              Image(systemName: "progress.indicator")
                .symbolEffect(.variableColor.iterative, isActive: motion.playsSymbolEffects)
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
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
        .transition(.opacity)
      }
    }
    .labelStyle(.tight)
    .font(.footnote)
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .animation(motion.animation(.state), value: step)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private func noteLine(_ note: WatchNote) -> some View {
    if let status = StatusIndicator(status: note.status) {
      VStack(spacing: 0) {
        StatusLabel(status)
          .fontWeight(.semibold)
        if note.status == .failed {
          Text("Recording saved on iPhone.")
            .minimumScaleFactor(0.8)
        }
      }
    } else {
      NavigationLink(value: note) {
        Label {
          Text(note.wearerTitle())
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

/// The voice ring around the screen's one central control, as large as the
/// style's ring allows in the space it is given, centred in it. The control
/// fills the ring but for a hairline, so the whole ring is the target.
///
/// The ring and its control are one view in every state: the tint, the
/// stroke (level, or the Undo window draining), the glyph and the fill change
/// in place. The control is two buttons, one on glass (Record, Undo: the
/// microphone is off and nothing is held) and one filled (Stop in red, Resume
/// in lime), that cross-fade where the fill changes kind.
private struct StageRing: View {
  let doubleTap: RecordingControl?
  @Environment(RecordingSession.self) private var model
  @Environment(\.watchStyle) private var style
  @Environment(\.motionPolicy) private var motion
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    GeometryReader { proxy in
      let diameter = min(proxy.size.width, proxy.size.height, style.ring.diameter)
      ZStack {
        ring
        controls
          .environment(\.ringControlDiameter, style.ring.controlDiameter(inRing: diameter))
      }
      .frame(width: diameter, height: diameter)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  // MARK: The ring

  private var accent: Color { Palette.accent.value(scheme: colorScheme, contrast: contrast).color }
  private var accentFill: Color {
    Palette.accentFill.value(scheme: colorScheme, contrast: contrast).color
  }

  private var isStopped: Bool {
    if case .stopped = model.screen { return true }
    return false
  }

  private var isWaiting: Bool {
    switch model.screen {
    case .paused, .interrupted: true
    default: false
    }
  }

  /// One timeline in every state, so the ring keeps its identity; it ticks
  /// only in the Undo window, and a second at a time under Reduce Motion.
  private var ring: some View {
    TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: !isStopped)) {
      context in
      let content: VoiceRing.Content
      let tint: Color
      let presentation: LevelPresentation
      switch model.screen {
      case .recording, .notSaving:
        content = .level(model.inputLevel)
        tint = Palette.live
        presentation = LevelPresentation(
          reduceMotion: reduceMotion, luminanceReduced: isLuminanceReduced)
      case .stopped(_, let undoUntil):
        let drain = UndoDrain(until: undoUntil, window: RecordingSession.undoSeconds)
        content = .progress(
          reduceMotion
            ? Double(drain.secondsLeft(at: context.date)) / drain.window
            : drain.remaining(at: context.date))
        tint = accent
        presentation = .resting
      case .ready, .paused, .interrupted:
        content = .level(0)
        tint = accent
        presentation = .resting
      }
      return VoiceRing(
        content, tint: tint, presentation: presentation, lineWidth: style.ring.lineWidth
      )
      .animation(motion.animation(.level), value: model.inputLevel)
      // The timeline redraws the ring itself, outside the screen's change;
      // the turn from the Undo window back to a closed ring sweeps shut.
      .animation(motion.animation(.state), value: isStopped)
    }
  }

  // MARK: The control

  private var controls: some View {
    let glassShows = model.screen == .ready || isStopped
    return ZStack {
      // Record: a lime microphone on neutral glass, the place the Wearer's
      // voice will go, in every style (a State wash is near black, so the
      // lime carries the colour). Red appears only once the microphone is
      // on. Undo takes the same glass, its glyph in the label colour.
      RingButton(
        face: RingButton.Face(
          systemImage: isStopped ? "arrow.uturn.backward" : "mic.fill",
          label: isStopped ? LocalizedStringKey("Undo") : LocalizedStringKey("Record"),
          glyph: isStopped ? Color.primary : accent),
        isShown: glassShows,
        action: { Task { isStopped ? await model.undo() : await model.start() } })
      // Stop in red while recording; Resume while waiting, a lime fill with
      // a black glyph and word: it carries on this Recording, where Record
      // starts a new one.
      RingButton(
        face: RingButton.Face(
          systemImage: isWaiting ? "play.fill" : "stop.fill",
          label: isWaiting ? LocalizedStringKey("Resume") : LocalizedStringKey("Stop"),
          showsWord: isWaiting,
          glyph: isWaiting ? Palette.onAccent : Color.white,
          tint: isWaiting ? accentFill : Palette.live),
        word: LocalizedStringKey("Resume"),
        isShown: !glassShows,
        doubleTap: doubleTap == (isWaiting ? .resume : .stop),
        action: { Task { isWaiting ? await model.resume() : await model.stop() } })
    }
  }
}

extension EnvironmentValues {
  /// The size of the label inside the ring's central control.
  @Entry var ringControlDiameter: CGFloat = 64
}

/// A circular control in the ring: a glyph, and under it a word when the
/// glyph alone would not say what it does and the word fits whole. The glyph
/// cross-fades from one glyph to the next, the word and the colours fade.
private struct RingButton: View {
  /// What the control looks like and says.
  struct Face: Equatable {
    let systemImage: String
    let label: LocalizedStringKey
    var showsWord = false
    let glyph: Color
    /// The fill of a filled control; nil for neutral glass (the microphone
    /// is off).
    var tint: Color?
  }

  let face: Face
  var word: LocalizedStringKey?
  let isShown: Bool
  var doubleTap = false
  let action: () -> Void
  @Environment(\.ringControlDiameter) private var diameter
  @Environment(\.motionPolicy) private var motion
  @State private var wordWidth: CGFloat = 0

  var body: some View {
    HeldWhileHidden(value: face, isShown: isShown) { face in
      button(face)
    }
    .opacity(isShown ? 1 : 0)
    .allowsHitTesting(isShown)
  }

  @ViewBuilder private func button(_ face: Face) -> some View {
    // Glyphs are sized to the drawn button, not to the text size: a glyph
    // that grew with Dynamic Type would overflow a small ring's button.
    let drawn = WatchStyle.RingStyle.controlFace(label: diameter)
    // In a small ring (a small Watch, a large text size) the glyph stands
    // alone and VoiceOver still reads the label.
    let wordShows = face.showsWord && word != nil && wordWidth <= diameter
    let button = Button(action: action) {
      ZStack {
        // One glyph per face, swapped with a short fade: the old glyph
        // leaves in its own colour and size, the new one arrives in its own.
        Image(systemName: face.systemImage)
          .font(.system(size: drawn * 0.45))
          .foregroundStyle(face.glyph)
          .scaleEffect(wordShows ? 0.67 : 1)
          .offset(y: wordShows ? -drawn * 0.1 : 0)
          .id(face.systemImage)
          .transition(motion.transition)
        if let word {
          Text(word)
            .font(.caption2.weight(.semibold))
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) {
              $0.size.width
            } action: {
              wordWidth = $0
            }
            .foregroundStyle(face.glyph)
            .offset(y: drawn * 0.2)
            .opacity(wordShows ? 1 : 0)
        }
      }
      .frame(width: diameter, height: diameter)
    }
    .buttonBorderShape(.circle)
    .handGestureShortcut(.primaryAction, isEnabled: doubleTap && isShown)
    .accessibilityHidden(!isShown)
    .accessibilityLabel(Text(face.label))
    if let tint = face.tint {
      button.buttonStyle(.glassProminent).tint(tint)
    } else {
      button.buttonStyle(.glass)
    }
  }
}

/// What a control shows, held while it is hidden: a control fading out keeps
/// the face it had, and one fading in arrives with its new face already on,
/// so a glyph or colour change plays only on a control in view.
private struct HeldWhileHidden<Value: Equatable, Content: View>: View {
  let value: Value
  let isShown: Bool
  @ViewBuilder let content: (Value) -> Content
  @Environment(\.motionPolicy) private var motion
  @State private var held: Value?

  private struct Key: Equatable {
    let value: Value
    let isShown: Bool
  }

  var body: some View {
    content(held ?? value)
      .onAppear { held = value }
      .onChange(of: Key(value: value, isShown: isShown)) { old, new in
        guard new.isShown else { return }
        // Shown already: the face changes in view, animated. Coming into
        // view: it takes the new face while still transparent. (No
        // transaction that disables animations: it would also take those of
        // the screen change it may be applied with.)
        if old.isShown {
          withAnimation(motion.animation(.state)) { held = new.value }
        } else {
          held = new.value
        }
      }
  }
}

/// Under the ring: the open Recording's controls in the bottom corners, where
/// watchOS puts a bottom toolbar's, and a line between them. Always laid out,
/// at the style's corner size, so the stage above keeps its height; at rest
/// it is empty and Recent, under the ring, shows through.
///
/// Stop sits where Mark was while recording, on the leading side, away from
/// Pause's place: pressing Pause twice never stops the Recording.
private struct StageFoot: View {
  let doubleTap: RecordingControl?
  /// Off while Recent is under the stage, so no control sits over its text.
  let isRevealed: Bool
  @Environment(RecordingSession.self) private var model
  @Environment(WatchTemplates.self) private var templates
  @Environment(\.watchStyle) private var style

  var body: some View {
    let isRecording = model.screen.activity == .recording
    let isSaving: Bool = if case .notSaving = model.screen { false } else { true }
    let isOpen = model.screen.isRecordingOpen && isRevealed
    let diameter = style.cornerControlDiameter
    ZStack {
      // Between the corners while they hold controls; the full width after
      // Stop, when they are empty.
      centre
        .opacity(isRevealed ? 1 : 0)
        .padding(.horizontal, isOpen ? diameter + Spacing.xs : 0)
      HStack(spacing: 0) {
        FootButton(
          systemImage: isRecording ? "flag.fill" : "stop.fill",
          label: isRecording ? LocalizedStringKey("Mark") : LocalizedStringKey("Stop"),
          isShown: isOpen && isSaving,
          doubleTap: doubleTap == (isRecording ? .mark : .stop),
          action: { Task { isRecording ? await model.mark() : await model.stop() } })
        Spacer(minLength: 0)
        FootButton(
          systemImage: "pause.fill", label: LocalizedStringKey("Pause"),
          isShown: isRecording && isRevealed,
          doubleTap: doubleTap == .pause, action: { Task { await model.pause() } })
      }
    }
    .frame(height: diameter)
    .padding(.horizontal, WatchStyle.cornerControlInset)
    .padding(.bottom, -WatchStyle.cornerControlOverhang)
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .allowsHitTesting(model.screen != .ready)
  }

  @ViewBuilder private var centre: some View {
    switch model.screen {
    case .recording(let startedAt):
      if let name = templates.name(for: model.mode, at: startedAt) {
        Label(name, systemImage: model.mode.systemImage)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .accessibilityLabel(Text("Template: \(name)", tableName: "Templates"))
          .transition(.opacity)
      }
    case .stopped(_, let undoUntil):
      UndoCountdown(undoUntil: undoUntil)
        .transition(.opacity)
    case .ready, .notSaving, .paused, .interrupted:
      EmptyView()
    }
  }
}

/// A glass control in a bottom corner of the stage, drawn at the style's
/// corner size. Its glyph cross-fades to the next (Mark becomes Stop on
/// a break); it fades in and out.
private struct FootButton: View {
  let systemImage: String
  let label: LocalizedStringKey
  let isShown: Bool
  let doubleTap: Bool
  let action: () -> Void
  @Environment(\.watchStyle) private var style
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    HeldWhileHidden(value: systemImage, isShown: isShown) { systemImage in
      button(systemImage)
    }
    .accessibilityLabel(Text(label))
    .opacity(isShown ? 1 : 0)
    .allowsHitTesting(isShown)
  }

  private func button(_ systemImage: String) -> some View {
    let diameter = style.cornerControlDiameter
    let label = max(diameter - 2 * WatchStyle.RingStyle.glassOutset, 0)
    return Button(action: action) {
      Image(systemName: systemImage)
        .font(.system(size: diameter * 0.4))
        .id(systemImage)
        .transition(motion.transition)
        .frame(width: label, height: label)
    }
    .buttonStyle(.glass)
    .buttonBorderShape(.circle)
    .frame(width: diameter, height: diameter)
    .handGestureShortcut(.primaryAction, isEnabled: doubleTap && isShown)
    .accessibilityHidden(!isShown)
  }
}

/// The seconds left to undo, under the ring; a second at a time.
private struct UndoCountdown: View {
  let undoUntil: Date
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    let drain = UndoDrain(until: undoUntil, window: RecordingSession.undoSeconds)
    TimelineView(.periodic(from: undoUntil.addingTimeInterval(-drain.window), by: 1)) { context in
      let seconds = drain.secondsLeft(at: context.date)
      Text("Undo in \(Text(seconds, format: .number).font(Typography.liveNumerals(.footnote)))")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .contentTransition(.numericText(countsDown: true))
        .animation(motion.animation(.feedback), value: seconds)
        .accessibilityHidden(true)
    }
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

#Preview {
  let requests = UserInfoOutbox(session: DefaultUserInfoSession(), key: "previewRequests")
  let sender = ChunkSender(session: SessionFileTransfer()) { _ in }
  NavigationStack {
    RecordScreen()
  }
  .environment(
    RecordingSession(
      source: MicrophoneSource(), recordedOn: .watch, transport: sender,
      store: ChunkStore(
        directory: FileManager.default.temporaryDirectory.appending(path: "PreviewChunks")),
      microphoneAllowed: { false })
  )
  .environment(RecordingSync(sender: sender))
  .environment(DoubleTapPreferences())
  .environment(WatchTemplates())
  .environment(WatchNotes(requests: requests))
}
