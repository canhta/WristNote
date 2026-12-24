import Foundation
import NoteKit
import Observation
import Synchronization
import TransferKit
import os

#if os(iOS) || os(watchOS)
  import AVFAudio
#endif

/// The record screen of either device, the same on both: one tap to start,
/// Stop then a 3-second Undo, Pause, Mark, and Resume after an interruption;
/// a Recording ended by itself (an interruption too long, a critically low
/// battery) leaves a notice. It builds and drives the `Recorder`, recovers
/// what a killed app left before the first start, follows what the Recorder
/// does by itself, and tells the app what happened through
/// `RecordingFeedback`, where the Watch plays haptics and the iPhone keeps
/// its Live Activity.
@MainActor @Observable
public final class RecordingSession {
  public enum Screen: Equatable, Sendable {
    case ready
    /// `startedAt` is moved forward by every pause, so a live timer shows recorded time only.
    case recording(startedAt: Date)
    /// The Recording is open and the microphone on, but the audio cannot be
    /// written, as when storage is full: the recorded time stands still.
    case notSaving(elapsed: TimeInterval)
    case stopped(startedAt: Date, undoUntil: Date)
    case paused(elapsed: TimeInterval)
    case interrupted(elapsed: TimeInterval)

    /// What Double Tap sees on this screen.
    public var activity: RecordingActivity {
      switch self {
      case .ready: .ready
      case .recording, .notSaving: .recording
      case .stopped: .undoing
      case .paused: .paused
      case .interrupted: .interrupted
      }
    }

    /// A Recording is open: recording, paused or interrupted, not in its Undo window.
    public var isRecordingOpen: Bool { activity.isRecordingOpen }
  }

  /// The words of the open Recording, written down as they are heard.
  public enum Reading: Equatable, Sendable {
    /// Nothing writes them down: no Recording is open, or this device has no
    /// live transcript.
    case off
    /// The language is being downloaded; what is said meanwhile is written
    /// down after it.
    case downloading(LiveTranscript)
    case following(LiveTranscript)
    /// This device could not write down more than this. The Recording goes on.
    case failed(LiveTranscript)

    /// What was read so far; nil while nothing writes it down.
    public var transcript: LiveTranscript? {
      switch self {
      case .off: nil
      case .downloading(let transcript), .following(let transcript), .failed(let transcript):
        transcript
      }
    }
  }

  /// Something the Wearer did that took effect.
  public enum Action: Equatable, Sendable {
    case started(noteID: UUID)
    case stopped
    case undone
    case marked
    case paused
    case resumed
  }

  public static let undoSeconds: TimeInterval = 3
  public static let undoWindow: Duration = .seconds(undoSeconds)
  /// How often a battery is looked at while a Recording is open.
  public static let batteryCheckInterval: Duration = .seconds(30)

  public private(set) var screen: Screen = .ready {
    didSet {
      guard screen != oldValue else { return }
      // The microphone stays open through the Undo window, so playback waits
      // for the screen to be ready, not only for the Stop.
      if screen == .ready { playback?.endHold() }
      if case .notSaving = oldValue { problem = nil }
      feedback?.screenChanged(from: oldValue, to: screen, mode: mode)
    }
  }
  /// The Note the open Recording becomes, until its Undo window is over: its
  /// Chunks may already be with the iPhone, but it is not a Note yet.
  public private(set) var openNoteID: UUID?
  /// The Mode of the Recording that is open or was last started.
  public private(set) var mode: Mode = .auto
  public private(set) var problem: LocalizedStringResource?
  /// Something the Wearer should know about the Recording that just ended.
  public private(set) var notice: LocalizedStringResource?
  public private(set) var markCount = 0
  /// The Recording that just started may hear other people, and the Wearer
  /// has not yet acknowledged that telling them is up to them: the
  /// explanation shows over the running Recording until Got it. It never
  /// holds a start back, so a Recording started from a Control, a
  /// notification or Siri with the wrist down records all the same.
  public private(set) var explainsEtiquette = false
  /// How loud the microphone hears the Wearer, 0 to 1, while recording; 0
  /// otherwise. The voice ring draws it.
  public private(set) var inputLevel: Double = 0
  /// The live transcript, until the Recording's Undo window is over.
  public private(set) var reading: Reading = .off

  /// Asked at each start, so a change of the Wearer's language counts.
  private let liveTranscriber: (@MainActor () -> any LiveTranscriber)?
  private let liveAudio = LiveAudio()
  private var follower: Task<Void, Never>?
  private let recorder: Recorder?
  /// Held whenever the microphone is a Recording's, or about to be.
  private let playback: (any Playback)?
  private let feedback: (any RecordingFeedback)?
  private let battery: (any BatteryGauge)?
  private let microphoneAllowed: @Sendable () async -> Bool
  /// Where the Wearer's having seen the etiquette explanation is kept.
  private let etiquetteSettings: UserDefaults
  /// Shares the Wearer's Got it with their other device.
  private let shareEtiquetteAcknowledgement: (@MainActor () -> Void)?
  private let now: @Sendable () -> Date
  /// Starts a timer on the session's clock: the function returned waits
  /// until the given time has passed since the timer started.
  private let timer: @Sendable () -> @Sendable (Duration) async throws -> Void
  /// A start is under way: a second one, such as a Control tapped twice, is
  /// ignored.
  private var isStarting = false
  private var notificationsAsked = false
  /// The Recordings that ended with audio still to be saved.
  private var waitingToSave: Set<UUID> = []
  /// The Recordings with Chunks the iPhone's pipeline has no room to take.
  private var waitingToHandOver: Set<UUID> = []
  private var preparation: Task<Void, Never>?
  private var undoTimer: Task<Void, Never>?
  private var batteryWatch: Task<Void, Never>?
  private var watches: [Task<Void, Never>] = []
  private static let logger = Logger(category: "RecordingSession")

  /// - Parameters:
  ///   - store: Where the Recording's Chunks are kept until acknowledged;
  ///     nil when it could not be opened, so nothing can be recorded.
  ///   - alerts: How the app tells the Wearer what the Recorder did by
  ///     itself (a haptic, a notification); the session follows it too.
  ///   - playback: What else plays audio on this device: it stops before
  ///     the microphone opens and plays nothing until the Recording, with its
  ///     Undo window, is over.
  ///   - battery: Looked at while a Recording is open; when it is
  ///     critical, the Recording ends with what was captured.
  ///   - liveTranscriber: Writes the words down while they are recorded;
  ///     nil where nothing shows them, as on the Watch.
  ///   - microphoneAllowed: Asks for the microphone; false stops the start.
  ///   - etiquetteSettings: Where the Wearer's having seen the etiquette
  ///     explanation is kept (`RecordingNotice`).
  ///   - shareEtiquetteAcknowledgement: Called after the Wearer's Got it is
  ///     kept: each device sends it to the other.
  public init<C: Clock<Duration>>(
    source: any AudioSource,
    recordedOn: RecordingSource,
    transport: any ChunkTransport,
    store: ChunkStore?,
    alerts: (any RecordingAlerts)? = nil,
    startSound: (any StartSound)? = nil,
    playback: (any Playback)? = nil,
    battery: (any BatteryGauge)? = nil,
    feedback: (any RecordingFeedback)? = nil,
    liveTranscriber: (@MainActor () -> any LiveTranscriber)? = nil,
    microphoneAllowed: @escaping @Sendable () async -> Bool,
    etiquetteSettings: UserDefaults = .standard,
    shareEtiquetteAcknowledgement: (@MainActor () -> Void)? = nil,
    clock: C = ContinuousClock(),
    now: @escaping @Sendable () -> Date = { .now },
    interruptionTimeout: Duration = .seconds(15 * 60)
  ) {
    self.playback = playback
    self.feedback = feedback
    self.battery = battery
    self.liveTranscriber = liveTranscriber
    self.microphoneAllowed = microphoneAllowed
    self.etiquetteSettings = etiquetteSettings
    self.shareEtiquetteAcknowledgement = shareEtiquetteAcknowledgement
    self.now = now
    timer = {
      let start = clock.now
      return { offset in try await clock.sleep(until: start.advanced(by: offset), tolerance: nil) }
    }
    guard let store else {
      recorder = nil
      problem = LocalizedStringResource(
        "Can’t save Recordings.", table: "Recording", bundle: .atURL(Bundle.module.bundleURL))
      return
    }
    let (raisedAlerts, raise) = AsyncStream.makeStream(of: RecordingAlert.self)
    let (levels, reportLevel) = AsyncStream.makeStream(
      of: Double.self, bufferingPolicy: .bufferingNewest(1))
    let liveAudio = liveAudio
    let copy: @Sendable ([Float]) -> Void = { liveAudio.send($0) }
    let recorder = Recorder(
      source: source,
      recordedOn: recordedOn,
      transport: transport,
      store: store,
      alerts: FollowedAlerts(app: alerts) { raise.yield($0) },
      startSound: startSound,
      playsStartSound: { RecordingNotice.playsStartSound(during: $0) },
      clock: clock,
      undoWindow: Self.undoWindow,
      interruptionTimeout: interruptionTimeout,
      now: now,
      inputLevel: { reportLevel.yield($0) },
      recorded: copy
    )
    self.recorder = recorder
    preparation = Task {
      do {
        try await recorder.recoverStoredRecordings()
      } catch {
        Self.logger.error("Stored Recordings were not recovered: \(error)")
      }
    }
    watches = [
      Task { [weak self] in
        for await level in levels { self?.inputLevel = level }
      },
      Task { [weak self] in
        for await alert in raisedAlerts { await self?.follow(alert) }
      },
    ]
    #if os(iOS) || os(watchOS)
      watches.append(
        Task { [weak self] in
          // A call or Siri deactivates the session (the 27 releases replace
          // the interruption notification with these).
          let deactivations = NotificationCenter.default.notifications(
            named: AVAudioSession.didBecomeInactiveNotification)
          for await notification in deactivations {
            let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
            guard (context as? AVAudioSession.DeactivationContext)?.source == .system else {
              continue
            }
            await self?.interrupt()
          }
        })
    #endif
  }

  isolated deinit {
    for watch in watches { watch.cancel() }
    undoTimer?.cancel()
    batteryWatch?.cancel()
    follower?.cancel()
  }

  /// Returns once the Recordings a killed app left are recovered and handed
  /// to the transport. Activate the transport's session after this.
  public func prepared() async {
    await preparation?.value
  }

  /// Starts a Recording at once, whatever started it. The first time one
  /// may hear other people, the etiquette explanation shows over it.
  public func start(mode: Mode = .auto) async {
    guard let recorder, screen == .ready, !isStarting else { return }
    isStarting = true
    defer { isStarting = false }
    await prepared()
    guard await microphoneAllowed() else {
      problem = LocalizedStringResource(
        "Allow the microphone in Settings.", table: "Recording",
        bundle: .atURL(Bundle.module.bundleURL))
      return
    }
    playback?.hold()
    follow(LiveTranscript())
    do {
      let noteID = try await recorder.start(mode: mode)
      self.mode = mode
      openNoteID = noteID
      problem = nil
      notice = nil
      markCount = 0
      screen = .recording(startedAt: now())
      watchBattery()
      explainsEtiquette = RecordingNotice.explainsEtiquette(during: mode, in: etiquetteSettings)
      feedback?.acted(.started(noteID: noteID))
      askForNotifications()
      await showWhetherSaving()
    } catch {
      stopFollowing()
      playback?.endHold()
      problem = LocalizedStringResource(
        "Couldn’t start recording.", table: "Recording", bundle: .atURL(Bundle.module.bundleURL))
    }
  }

  /// The Wearer changed the language they are heard in: what was read stays,
  /// and the words from here on are heard in the new one.
  public func liveTranscriberChanged() {
    guard screen != .ready, var transcript = reading.transcript else { return }
    transcript.endParagraph()
    follow(transcript)
  }

  /// Writes the open Recording's words down after what `transcript` holds.
  private func follow(_ transcript: LiveTranscript) {
    guard let transcriber = liveTranscriber?() else { return }
    follower?.cancel()
    reading = .following(transcript)
    let events = transcriber.hear(
      liveAudio.open(), sampleRate: ChunkFormat.standard.sampleRate)
    follower = Task { [weak self] in
      var transcript = transcript
      do {
        for try await event in events {
          guard !Task.isCancelled else { return }
          switch event {
          case .downloading:
            self?.reading = .downloading(transcript)
            continue
          case .listening: break
          case .guess(let text): transcript.hear(text, isFinal: false)
          case .final(let text): transcript.hear(text, isFinal: true)
          }
          self?.reading = .following(transcript)
        }
      } catch {
        guard !Task.isCancelled else { return }
        Self.logger.error("The live transcript stopped: \(error)")
        transcript.endParagraph()
        self?.reading = .failed(transcript)
      }
    }
  }

  private func stopFollowing() {
    follower?.cancel()
    follower = nil
    liveAudio.close()
    reading = .off
  }

  /// Asks once, after the first Recording starts: the alerts that need
  /// notifications are about a running Recording (HIG, privacy: ask in
  /// context, not at launch).
  private func askForNotifications() {
    guard !notificationsAsked, let feedback else { return }
    notificationsAsked = true
    Task { await feedback.askForNotifications() }
  }

  /// Got it on this device, over a Recording or in iPhone onboarding: the
  /// explanation closes and is not shown again, here or on the other device.
  public func acknowledgeEtiquette() {
    etiquetteAcknowledgedElsewhere()
    shareEtiquetteAcknowledgement?()
  }

  /// Got it arrived from the other device: the explanation closes and is not
  /// shown again here, and nothing is sent back.
  public func etiquetteAcknowledgedElsewhere() {
    explainsEtiquette = false
    RecordingNotice.acknowledgeEtiquette(in: etiquetteSettings)
  }

  /// The explanation was closed without Got it: the Recording carries on,
  /// and the explanation shows again over the next one that may hear other
  /// people.
  public func dismissEtiquette() {
    explainsEtiquette = false
  }

  /// Stops the Recording. While recording, Undo is offered for
  /// `undoWindow`; a paused or interrupted Recording has no audio to take
  /// back, so it ends at once.
  public func stop() async {
    guard let recorder else { return }
    switch screen {
    case .recording, .notSaving:
      let startedAt = now().addingTimeInterval(-recordedTime)
      await recorder.stop()
      let undoUntil = now().addingTimeInterval(Self.undoSeconds)
      let stopped = Screen.stopped(startedAt: startedAt, undoUntil: undoUntil)
      screen = stopped
      feedback?.acted(.stopped)
      let wait = timer()
      undoTimer = Task { [weak self] in
        do {
          try await wait(Self.undoWindow)
        } catch {
          return
        }
        guard let self, self.screen == stopped else { return }
        self.showReady()
      }
    case .paused, .interrupted:
      await recorder.stop()
      feedback?.acted(.stopped)
      showReady()
    case .ready, .stopped:
      return
    }
  }

  /// Carries on in the same Recording while the Undo window is open, keeping
  /// the audio captured since the stop.
  public func undo() async {
    guard let recorder, case .stopped(let startedAt, _) = screen else { return }
    undoTimer?.cancel()
    undoTimer = nil
    if await recorder.undo() {
      screen = .recording(startedAt: startedAt)
      feedback?.acted(.undone)
      await showWhetherSaving()
    } else {
      showReady()
    }
  }

  public func mark() async {
    guard let recorder, case .recording = screen, await recorder.mark() != nil else { return }
    markCount += 1
    feedback?.acted(.marked)
  }

  public func pause() async {
    guard let recorder, screen.activity == .recording else { return }
    let elapsed = recordedTime
    await recorder.pause()
    screen = .paused(elapsed: elapsed)
    feedback?.acted(.paused)
  }

  /// Continues the Recording after a pause or an interruption. A call that
  /// still holds the microphone makes this fail; the Recording stays
  /// interrupted and the Wearer can try again.
  public func resume() async {
    guard let recorder else { return }
    let elapsed: TimeInterval
    switch screen {
    case .paused(let seconds), .interrupted(let seconds): elapsed = seconds
    default: return
    }
    do {
      if try await recorder.resume() {
        problem = nil
        screen = .recording(startedAt: now().addingTimeInterval(-elapsed))
        feedback?.acted(.resumed)
        await showWhetherSaving()
      }
    } catch Recorder.RecorderError.microphoneUnavailable {
      problem = LocalizedStringResource(
        "Can’t resume during a call.", table: "Recording",
        bundle: .atURL(Bundle.module.bundleURL))
    } catch {
      problem = LocalizedStringResource(
        "Not saving. Free up storage.", table: "Recording",
        bundle: .atURL(Bundle.module.bundleURL))
    }
  }

  /// The system took the microphone, for a call or Siri. The Recording waits
  /// for the Wearer to resume it.
  public func interrupt() async {
    await recorder?.interrupt()
  }

  #if DEBUG
    /// Moves the open Recording's start back, for a screenshot of a long
    /// elapsed time.
    public func backdate(by interval: TimeInterval) {
      if case .recording(let startedAt) = screen {
        screen = .recording(startedAt: startedAt.addingTimeInterval(-interval))
      }
    }
  #endif

  /// The time recorded so far in the open Recording.
  private var recordedTime: TimeInterval {
    switch screen {
    case .recording(let startedAt), .stopped(let startedAt, _): now().timeIntervalSince(startedAt)
    case .notSaving(let elapsed), .paused(let elapsed), .interrupted(let elapsed): elapsed
    case .ready: 0
    }
  }

  /// Shows whether the open Recording's audio is being written. It asks the
  /// Recorder, so an alert that arrives before the screen shows the Recording
  /// is not lost.
  private func showWhetherSaving() async {
    guard let isSaving = await recorder?.isSaving else { return }
    switch screen {
    case .recording where !isSaving:
      screen = .notSaving(elapsed: recordedTime)
      problem = LocalizedStringResource(
        "Not saving. Free up storage.", table: "Recording",
        bundle: .atURL(Bundle.module.bundleURL))
    case .notSaving where isSaving:
      screen = .recording(startedAt: now().addingTimeInterval(-recordedTime))
    default:
      break
    }
  }

  /// Brings the screen in line with what the Recorder did by itself.
  private func follow(_ alert: RecordingAlert) async {
    switch alert {
    case .interrupted:
      switch screen {
      case .recording, .notSaving, .paused:
        screen = .interrupted(elapsed: recordedTime)
      default:
        break
      }
    case .resumed:
      if case .interrupted(let elapsed) = screen {
        screen = .recording(startedAt: now().addingTimeInterval(-elapsed))
      }
    case .notSaving, .savingAgain:
      await showWhetherSaving()
    case .endedPartial, .endedMissingAudio:
      notice = LocalizedStringResource(
        "Saved as a partial Note.", table: "Recording", bundle: .atURL(Bundle.module.bundleURL))
      showReady()
    case .endedOnLowBattery:
      notice = LocalizedStringResource(
        "Saved. Battery low.", table: "Recording", bundle: .atURL(Bundle.module.bundleURL))
      showReady()
    case .waitingToSave(let noteID):
      waitingToSave.insert(noteID)
      notice = nil
      showWhetherWaitingToSave()
    case .savedAfterWaiting(let noteID, let isPartial):
      waitingToSave.remove(noteID)
      showWhetherWaitingToSave()
      if isPartial, screen == .ready {
        notice = LocalizedStringResource(
          "Saved as a partial Note.", table: "Recording", bundle: .atURL(Bundle.module.bundleURL))
      }
    }
  }

  /// Whether the iPhone's own pipeline could not take a Chunk of the Recording
  /// yet, as with storage full (`LocalChunkTransport`).
  public func handOver(of noteID: UUID, isWaiting: Bool) {
    if isWaiting {
      waitingToHandOver.insert(noteID)
    } else if waitingToHandOver.remove(noteID) == nil {
      return
    }
    showWhetherWaitingToSave()
  }

  /// The Note was deleted: what is left of its Recording goes, and nothing
  /// waits for it any more.
  public func noteDeleted(_ noteID: UUID) async {
    await recorder?.forget(noteID: noteID)
    let wasSaving = waitingToSave.remove(noteID) != nil
    let wasHandingOver = waitingToHandOver.remove(noteID) != nil
    if wasSaving || wasHandingOver { showWhetherWaitingToSave() }
  }

  /// The Wearer has had time to read the notice.
  public func dismissNotice() {
    notice = nil
  }

  /// Between Recordings, says that an ended one still needs room, or that
  /// nothing is wrong any more.
  private func showWhetherWaitingToSave() {
    guard screen == .ready else { return }
    problem =
      waitingToSave.isEmpty && waitingToHandOver.isEmpty
      ? nil
      : LocalizedStringResource(
        "Free up storage to finish saving.", table: "Recording",
        bundle: .atURL(Bundle.module.bundleURL))
  }

  private func showReady() {
    undoTimer?.cancel()
    undoTimer = nil
    batteryWatch?.cancel()
    batteryWatch = nil
    stopFollowing()
    openNoteID = nil
    screen = .ready
    showWhetherWaitingToSave()
  }

  /// Looks at the battery every `batteryCheckInterval` from the start, while
  /// the Recording is open or in its Undo window.
  private func watchBattery() {
    batteryWatch?.cancel()
    batteryWatch = nil
    guard let battery else { return }
    let wait = timer()
    batteryWatch = Task { [weak self] in
      var checks = 1
      while !Task.isCancelled {
        do {
          // Each check's moment is fixed from the start, so a late wake-up
          // never pushes the next one back.
          try await wait(Self.batteryCheckInterval * checks)
        } catch {
          return
        }
        checks += 1
        guard battery.isCritical else { continue }
        await self?.recorder?.criticalBatteryReached()
        return
      }
    }
  }
}

/// Carries the audio being recorded to the live transcript that is open, if
/// any. What a slow transcriber has not taken is dropped, oldest first, past
/// about two minutes, so a model still downloading never fills the memory.
private final class LiveAudio: Sendable {
  private let continuation = Mutex<AsyncStream<[Float]>.Continuation?>(nil)

  func open() -> AsyncStream<[Float]> {
    let (stream, new) = AsyncStream.makeStream(
      of: [Float].self, bufferingPolicy: .bufferingNewest(600))
    replace(with: new)
    return stream
  }

  func send(_ samples: [Float]) {
    _ = continuation.withLock { $0?.yield(samples) }
  }

  func close() {
    replace(with: nil)
  }

  private func replace(with new: AsyncStream<[Float]>.Continuation?) {
    let old = continuation.withLock { current in
      defer { current = new }
      return current
    }
    old?.finish()
  }
}

/// What the app does when a Recording changes: the Watch plays haptics and
/// shows the Control's state; the iPhone keeps the Live Activity.
@MainActor public protocol RecordingFeedback: AnyObject {
  /// Something the Wearer did took effect.
  func acted(_ action: RecordingSession.Action)
  /// The record screen changed, by the Wearer or by what the Recorder did by
  /// itself. `mode` is the Recording's.
  func screenChanged(
    from old: RecordingSession.Screen, to new: RecordingSession.Screen, mode: Mode)
  /// Asked once, after the first Recording starts.
  func askForNotifications() async
}

/// A battery that can say it is too low to keep recording.
@MainActor public protocol BatteryGauge {
  /// Critically low and not charging.
  var isCritical: Bool { get }
}

/// Hands each alert of the Recorder to the app, then to the session.
private struct FollowedAlerts: RecordingAlerts {
  let app: (any RecordingAlerts)?
  let follow: @Sendable (RecordingAlert) -> Void

  init(app: (any RecordingAlerts)?, follow: @escaping @Sendable (RecordingAlert) -> Void) {
    self.app = app
    self.follow = follow
  }

  func raise(_ alert: RecordingAlert) {
    app?.raise(alert)
    follow(alert)
  }
}
