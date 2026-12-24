import CaptureKit
import DesignKit
import EngineKit
import NoteKit
import SwiftUI

/// The iPhone's record screen (DESIGN.md, iPhone Recording), a sheet the
/// Wearer swipes down to use the rest of the app while the Recording runs on
/// (`RecordingBar`): the elapsed time on top; the words as they are heard;
/// Mark, Stop in the red voice ring, and Pause at the bottom, each in one
/// place from Start to Undo. Red only while the microphone is on.
struct PhoneRecordView: View {
  @Environment(RecordingSession.self) private var model
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    // The words fade out before the header and the controls, which stand on
    // the sheet's own colour, so nothing shows through them.
    LiveTranscriptView()
      .safeAreaInset(edge: .top, spacing: 0) {
        VStack(spacing: 0) {
          RecordHeader()
          SpokenLanguageMenu()
        }
        .padding(.top, Spacing.xl)
        .padding(.horizontal, Spacing.xl)
        .frame(maxWidth: .infinity)
        .background { SheetEdge(edge: .top) }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        RecordControls()
          .padding(.horizontal, Spacing.xl)
          .padding(.top, Spacing.s)
          .padding(.bottom, Spacing.l)
          .background { SheetEdge(edge: .bottom) }
      }
      .animation(motion.animation(.state), value: model.screen)
      .presentationDetents([.large])
      .presentationDragIndicator(.visible)
      .presentationBackground(SheetEdge.color)
      .sheet(
        isPresented: Binding(
          get: { model.explainsEtiquette },
          set: { if !$0 { model.dismissEtiquette() } })
      ) {
        EtiquetteSheet(mode: model.mode) { model.acknowledgeEtiquette() }
      }
  }
}

/// The sheet's colour behind its header or controls, and a short fade from it
/// into the words.
private struct SheetEdge: View {
  let edge: VerticalEdge
  static let color = Color(.systemGroupedBackground)
  static let fade = Spacing.xl

  var body: some View {
    Self.color
      .ignoresSafeArea()
      .overlay(alignment: edge == .top ? .bottom : .top) {
        LinearGradient(
          colors: [Self.color, Self.color.opacity(0)],
          startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: Self.fade)
        .offset(y: edge == .top ? Self.fade : -Self.fade)
      }
      .allowsHitTesting(false)
  }
}

/// The time recorded so far: running with each second, or standing still
/// while the Recording waits or can't be saved.
struct RecordedTime: View {
  let screen: RecordingSession.Screen
  let style: Font.TextStyle
  /// Secondary while it stands still.
  var dimsWhenHeld = true
  @Environment(\.motionPolicy) private var motion

  var body: some View {
    Group {
      switch screen {
      case .recording(let startedAt):
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
          let seconds = Int(context.date.timeIntervalSince(startedAt))
          text(seconds)
            .contentTransition(.numericText())
            .animation(motion.animation(.feedback), value: seconds)
        }
      case .notSaving(let elapsed), .paused(let elapsed), .interrupted(let elapsed):
        text(Int(elapsed))
          .foregroundStyle(dimsWhenHeld ? .secondary : .primary)
      case .stopped(let startedAt, let undoUntil):
        text(
          Int(
            undoUntil.addingTimeInterval(-RecordingSession.undoSeconds)
              .timeIntervalSince(startedAt))
        )
        .foregroundStyle(dimsWhenHeld ? .secondary : .primary)
      case .ready:
        EmptyView()
      }
    }
    .font(Typography.liveNumerals(style))
  }

  private func text(_ seconds: Int) -> some View {
    Text(ElapsedTime.text(seconds: seconds, luminanceReduced: false))
      .accessibilityLabel(
        Text(
          Duration.seconds(seconds),
          format: .units(allowed: [.hours, .minutes, .seconds], width: .wide)))
  }
}

/// The time, the state in a word when it is not simply recording, else the
/// Mode and the Marks, and a problem on its own line. At accessibility sizes a
/// problem takes the Mode's place, its words no larger than what leaves the
/// controls on screen.
private struct RecordHeader: View {
  @Environment(RecordingSession.self) private var model
  @Environment(\.motionPolicy) private var motion
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var isRecording: Bool { if case .recording = model.screen { true } else { false } }

  var body: some View {
    VStack(spacing: Spacing.xs) {
      HStack(spacing: Spacing.s) {
        if isRecording {
          LiveDot()
        }
        RecordedTime(screen: model.screen, style: .largeTitle)
        if isRecording, reduceMotion {
          Image(systemName: "waveform", variableValue: VoiceRing.steppedLevel(model.inputLevel))
            .foregroundStyle(Palette.live)
            .accessibilityHidden(true)
        }
      }
      HStack(spacing: Spacing.m) {
        if let state = model.screen.stateWord {
          Text(state)
        } else if model.problem == nil || !dynamicTypeSize.isAccessibilitySize,
          let name = model.mode.wearerName()
        {
          Label(name, systemImage: model.mode.systemImage)
        }
        if model.markCount > 0 {
          Label {
            Text(model.markCount, format: .number)
              .contentTransition(.numericText())
          } icon: {
            Image(systemName: "flag.fill")
              .symbolEffect(.bounce, options: .nonRepeating, value: model.markCount)
          }
          .foregroundStyle(Palette.accent)
          .accessibilityLabel(Text("\(model.markCount) Marks"))
        }
      }
      .labelStyle(.tight)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      .animation(motion.animation(.feedback), value: model.markCount)
      if let problem = model.problem {
        ProblemLabel(problem)
          .font(.footnote)
          .dynamicTypeSize(...DynamicTypeSize.accessibility3)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

extension RecordingSession.Screen {
  /// The state in a word while the Recording is not simply running.
  var stateWord: LocalizedStringKey? {
    switch self {
    case .ready, .recording, .notSaving: nil
    case .paused: "Paused"
    case .interrupted: "Interrupted"
    case .stopped: "Stopped"
    }
  }
}

/// The red dot that says the microphone is on. Steady: the iPhone has
/// nothing that loops (DESIGN.md, Motion).
struct LiveDot: View {
  var body: some View {
    Image(systemName: "circle.fill")
      .font(.footnote)
      .foregroundStyle(Palette.live)
      .accessibilityLabel("Recording")
  }
}

/// The words as they are heard, the newest at the bottom: it follows them
/// until the Wearer scrolls up to read, and again once they are back at the
/// end. Words that may still change are secondary, in the place they settle.
private struct LiveTranscriptView: View {
  @Environment(RecordingSession.self) private var model
  @State private var position = ScrollPosition(edge: .bottom)
  @State private var follows = true
  /// Where the words were when a finger took them; nil once they rest.
  @State private var takenAt: CGFloat?
  @Environment(\.motionPolicy) private var motion
  /// How far from the end still counts as reading along: about two lines,
  /// which may come while the words are still gliding.
  @ScaledMetric(relativeTo: .title3) private var endSlack: CGFloat = 60

  /// Why no words come, while none do.
  private var status: LocalizedStringKey? {
    switch model.reading {
    case .off: nil
    case .downloading: "Downloading language…"
    case .following(let transcript): transcript.isEmpty ? "Listening…" : nil
    case .failed: "Live transcript stopped. Your Note will still be written."
    }
  }

  var body: some View {
    if let transcript = model.reading.transcript, !transcript.isEmpty {
      words(transcript)
    } else {
      Group {
        if let status { Text(status) }
      }
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
      .padding(.horizontal, Spacing.xl)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func words(_ transcript: LiveTranscript) -> some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: Spacing.m) {
        ForEach(Array(transcript.paragraphs.enumerated()), id: \.offset) { _, paragraph in
          Text(Self.text(paragraph))
        }
        .font(.title3)
        if let status {
          Text(status)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Spacing.xl)
      .padding(.vertical, SheetEdge.fade)
    }
    .scrollPosition($position)
    // Only the Wearer's own scrolling decides, once it rests: any way back
    // stops the following, however short, and reaching the end resumes it.
    .onScrollPhaseChange { _, phase, context in
      let offset = context.geometry.contentOffset.y
      switch phase {
      case .tracking, .interacting:
        if takenAt == nil { takenAt = offset }
      case .idle:
        guard let start = takenAt else { return }
        takenAt = nil
        if offset < start - Self.nudge {
          follows = false
        } else if isAtEnd(context.geometry) {
          follows = true
        }
        followTheEnd()
      default: break
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if !follows {
        Button {
          follows = true
          withAnimation(motion.animation(.state)) { followTheEnd() }
        } label: {
          Image(systemName: "arrow.down")
            .font(.headline)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 32, height: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Latest Words")
        .padding(.trailing, Spacing.l)
        .transition(.opacity)
      }
    }
    .animation(motion.animation(.feedback), value: follows)
    // Room lost to a problem's line above, as well as new words.
    .onScrollGeometryChange(for: CGFloat.self) {
      $0.containerSize.height
    } action: { _, _ in
      followTheEnd()
    }
    .onChange(of: transcript) { followTheEnd() }
    .onChange(of: status) { followTheEnd() }
  }

  private func followTheEnd() {
    if follows, takenAt == nil { position.scrollTo(edge: .bottom) }
  }

  /// A finger that only rests on the words moves them this little.
  private static let nudge: CGFloat = 8

  private func isAtEnd(_ geometry: ScrollGeometry) -> Bool {
    geometry.visibleRect.maxY - geometry.contentInsets.bottom
      >= geometry.contentSize.height - endSlack
  }

  private static func text(_ paragraph: LiveTranscript.Paragraph) -> AttributedString {
    var text = AttributedString(paragraph.settled)
    if !paragraph.forming.isEmpty {
      var forming = AttributedString((paragraph.settled.isEmpty ? "" : " ") + paragraph.forming)
      forming.foregroundColor = .secondary
      text += forming
    }
    return text
  }
}

/// The language the words are heard in, which the Wearer can change as they
/// speak. Gone after Stop, its room kept.
private struct SpokenLanguageMenu: View {
  @Environment(RecordingSession.self) private var model
  @Environment(EngineSetup.self) private var engineSetup

  private var isOffered: Bool {
    model.screen.isRecordingOpen && model.reading != .off
  }

  var body: some View {
    @Bindable var setup = engineSetup
    Menu {
      Picker("Spoken Language", selection: $setup.settings.spokenLanguage) {
        Text("English").tag(SpokenLanguage.english)
        Text("Tiếng Việt").tag(SpokenLanguage.vietnamese)
      }
    } label: {
      HStack(spacing: Spacing.xs) {
        switch setup.settings.spokenLanguage {
        case .english: Text("English")
        case .vietnamese: Text("Tiếng Việt")
        }
        Image(systemName: "chevron.up.chevron.down")
          .imageScale(.small)
      }
      .font(.footnote.weight(.semibold))
      .frame(minHeight: 44)
      .contentShape(.rect)
    }
    .accessibilityLabel("Spoken Language")
    .accessibilityValue(
      setup.settings.spokenLanguage == .english ? Text("English") : Text("Tiếng Việt")
    )
    .onChange(of: setup.settings.spokenLanguage) { model.liveTranscriberChanged() }
    .opacity(isOffered ? 1 : 0)
    .disabled(!isOffered)
    .accessibilityHidden(!isOffered)
  }
}

/// Mark, the ring and Pause. The ring holds what the Wearer most likely wants:
/// Stop while recording, Resume while it waits, Undo just after Stop. While
/// it waits, Stop is where Mark was, not Pause: a second tap on Pause must
/// not stop the Recording.
private struct RecordControls: View {
  @Environment(RecordingSession.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.motionPolicy) private var motion

  private enum Size {
    static let ring: CGFloat = 132
    static let button: CGFloat = 88
    static let glyph: Font = .system(size: 32, weight: .semibold)
  }

  var body: some View {
    HStack(alignment: .center, spacing: Spacing.s) {
      Group { leading }
        .frame(maxWidth: .infinity)
      ring
        .frame(width: Size.ring, height: Size.ring)
      Group { trailing }
        .frame(maxWidth: .infinity)
    }
  }

  @ViewBuilder private var leading: some View {
    switch model.screen {
    case .recording:
      SideButton("Mark", systemImage: "flag.fill") { await model.mark() }
    case .notSaving:
      SideButton("Mark", systemImage: "flag.fill") { await model.mark() }
        .disabled(true)
    case .paused, .interrupted:
      SideButton("Stop", systemImage: "stop.fill") { await model.stop() }
    case .stopped, .ready:
      Color.clear.frame(height: 0)
    }
  }

  @ViewBuilder private var trailing: some View {
    switch model.screen {
    case .recording, .notSaving:
      SideButton("Pause", systemImage: "pause.fill") { await model.pause() }
    case .paused, .interrupted, .stopped, .ready:
      Color.clear.frame(height: 0)
    }
  }

  @ViewBuilder private var ring: some View {
    switch model.screen {
    case .recording, .notSaving:
      ZStack {
        VoiceRing(
          .level(model.inputLevel), tint: Palette.live,
          presentation: LevelPresentation(reduceMotion: reduceMotion, luminanceReduced: false)
        )
        .animation(motion.animation(.level), value: model.inputLevel)
        Button {
          Task { await model.stop() }
        } label: {
          Image(systemName: "stop.fill")
            .font(Size.glyph)
            .frame(width: Size.button, height: Size.button)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(Palette.live)
        .accessibilityLabel("Stop")
      }
    case .paused, .interrupted:
      ZStack {
        VoiceRing(.level(0), tint: Palette.accent, presentation: .resting)
        Button {
          Task { await model.resume() }
        } label: {
          Image(systemName: "play.fill")
            .font(Size.glyph)
            .foregroundStyle(Palette.accent)
            .frame(width: Size.button, height: Size.button)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Resume")
      }
    case .stopped(_, let undoUntil):
      UndoRing(undoUntil: undoUntil, buttonSize: Size.button) { Task { await model.undo() } }
    case .ready:
      // The sheet is going away.
      Color.clear
    }
  }
}

/// A round glass button with its word under it, as on the Phone app's call
/// screen. The word stops growing where it would break; touch and hold shows
/// it large.
private struct SideButton: View {
  let title: LocalizedStringKey
  let systemImage: String
  let action: () async -> Void

  init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () async -> Void) {
    self.title = title
    self.systemImage = systemImage
    self.action = action
  }

  var body: some View {
    VStack(spacing: Spacing.xs) {
      Button {
        Task { await action() }
      } label: {
        Image(systemName: systemImage)
          .font(.title3)
          // No larger than the ring's own.
          .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          .frame(width: 44, height: 44)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .accessibilityLabel(title)
      Text(title)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityHidden(true)
    }
    .accessibilityShowsLargeContentViewer {
      Label(title, systemImage: systemImage)
    }
  }
}

/// Stop, with a way back: the ring drains over the Undo window around the
/// word Undo, which is not a curved arrow: that reads as Back.
private struct UndoRing: View {
  let undoUntil: Date
  let buttonSize: CGFloat
  let undo: () -> Void
  @Environment(\.motionPolicy) private var motion

  private var drain: UndoDrain {
    UndoDrain(until: undoUntil, window: RecordingSession.undoSeconds)
  }

  var body: some View {
    ZStack {
      if motion.reduceMotion {
        TimelineView(.periodic(from: undoUntil.addingTimeInterval(-drain.window), by: 1)) {
          VoiceRing(
            .progress(Double(drain.secondsLeft(at: $0.date)) / drain.window), tint: Palette.accent)
        }
      } else {
        TimelineView(.animation) {
          VoiceRing(.progress(drain.remaining(at: $0.date)), tint: Palette.accent)
        }
      }
      Button(action: undo) {
        Text("Undo")
          .font(.headline)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .padding(.horizontal, Spacing.xs)
          .frame(width: buttonSize, height: buttonSize)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .accessibilityValue("\(drain.secondsLeft(at: .now)) seconds to undo")
    }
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
