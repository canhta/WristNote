import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import WatchKit
import os

/// Drives the record screen: one tap to start, one tap to stop, then a
/// 3-second Undo; Pause, Mark and resuming after an interruption; and how far
/// the latest Recording has got to the iPhone.
@MainActor @Observable
final class RecordingModel {
  enum Screen: Equatable {
    case ready
    /// `startedAt` is moved forward by every pause, so a live timer shows recorded time only.
    case recording(startedAt: Date)
    case stopped(startedAt: Date, undoUntil: Date)
    case paused(elapsed: TimeInterval)
    case interrupted(elapsed: TimeInterval)

    /// What Double Tap sees on this screen.
    var activity: RecordingActivity {
      switch self {
      case .ready: .ready
      case .recording: .recording
      case .stopped: .undoing
      case .paused: .paused
      case .interrupted: .interrupted
      }
    }

    /// A Recording is open: recording, paused or interrupted.
    var isRecordingOpen: Bool { activity.isRecordingOpen }
  }

  /// Below this, with the Watch off its charger, a Recording ends by itself.
  static let criticalBatteryLevel: Float = 0.05
  static let batteryCheckInterval: Duration = .seconds(30)

  static let undoSeconds: TimeInterval = 3
  static let undoWindow: Duration = .seconds(undoSeconds)

  private(set) var screen: Screen = .ready
  /// The Mode of the Recording that is open or was last started.
  private(set) var mode: Mode = .auto
  private(set) var problem: LocalizedStringResource?
  /// Something the Wearer should know about the Recording that just ended.
  private(set) var notice: LocalizedStringResource?
  private(set) var markCount = 0
  /// The Wearer is owed the one-time explanation of their responsibility to
  /// say they are recording.
  private(set) var explainsEtiquette = false
  /// The latest Recording's transfer to the iPhone.
  private(set) var sync: SyncProgress?
  /// How loud the microphone hears the Wearer, 0 to 1, while recording; 0
  /// otherwise. The voice ring draws it.
  private(set) var inputLevel: Double = 0

  private let recorder: Recorder?
  private let alerts: WatchRecordingAlerts
  /// Whether this launch has asked for notifications. They are asked for
  /// once a Recording is running, where the alerts they carry are about
  /// (HIG, privacy: ask in context, not at launch).
  private var notificationsAsked = false
  private let link: WatchChunkLink?
  private var latestNoteID: UUID?
  private var batteryWatch: Task<Void, Never>?
  private var interruptionWatch: Task<Void, Never>?
  private var openWatch: Task<Void, Never>?
  private var commandWatch: Task<Void, Never>?
  private var preparation: Task<Void, Never>?

  /// - Parameters:
  ///   - noteArrived: Called with each ready Note the iPhone sends over the
  ///     same session.
  ///   - settingsArrived: Called with the Double Tap settings the Wearer set
  ///     on the iPhone.
  ///   - promptArrived: Called when the iPhone offers a Recording, such as
  ///     for the calendar event that is about to start.
  ///   - deliveryArrived: Called with whether a delivery the Wearer asked
  ///     for, such as Add to Reminders, worked.
  ///   - templateNamesArrived: Called with the Template names the iPhone
  ///     last sent, also on launch.
  ///   - evidence: Where the Evidence clips the iPhone sends are kept.
  ///   - evidenceChanged: Called with a Note whose clips arrived or expired.
  ///   - questions: Receives the iPhone's answers to the Wearer's questions,
  ///     and the clips of their Evidence.
  init(
    noteArrived: @escaping @Sendable (WatchNote) -> Void,
    settingsArrived: @escaping @Sendable (DoubleTapSettings) -> Void,
    promptArrived: @escaping @Sendable (RecordPrompt) -> Void,
    deliveryArrived: @escaping @Sendable (DeliveryResult) -> Void,
    templateNamesArrived: @escaping @Sendable (WatchTemplateNames) -> Void,
    evidence: ClipStore,
    evidenceChanged: @escaping @Sendable (UUID) -> Void,
    questions: QuestionModel
  ) {
    let (raisedAlerts, raise) = AsyncStream.makeStream(of: RecordingAlert.self)
    let (levels, reportLevel) = AsyncStream.makeStream(
      of: Double.self, bufferingPolicy: .bufferingNewest(1))
    let alerts = WatchRecordingAlerts { raise.yield($0) }
    self.alerts = alerts
    do {
      let store = try ChunkStore.applicationSupport()
      let link = WatchChunkLink(
        fileLocation: { store.fileURL(for: $0) },
        acknowledge: { try store.acknowledge($0) },
        noteArrived: noteArrived,
        settingsArrived: settingsArrived,
        promptArrived: promptArrived,
        deliveryArrived: deliveryArrived,
        templateNamesArrived: templateNamesArrived,
        replyArrived: { reply in Task { @MainActor in questions.replyArrived(reply) } },
        evidence: evidence,
        evidenceChanged: evidenceChanged,
        answerClips: questions.clips,
        answerClipArrived: { clip in Task { @MainActor in questions.clipArrived(clip) } }
      )
      self.link = link
      #if DEBUG
        let source: any AudioSource = SilentSource.isAsked ? SilentSource() : MicrophoneSource()
      #else
        let source: any AudioSource = MicrophoneSource()
      #endif
      #if DEBUG
        let startSound: (any StartSound)? = SilentSource.isAsked ? nil : AudibleStartSound()
      #else
        let startSound: (any StartSound)? = AudibleStartSound()
      #endif
      recorder = Recorder(
        source: source,
        transport: link.sender,
        store: store,
        alerts: alerts,
        startSound: startSound,
        playsStartSound: { RecordingNotice.playsStartSound() },
        undoWindow: Self.undoWindow,
        inputLevel: { reportLevel.yield($0) }
      )
    } catch {
      link = nil
      recorder = nil
      problem = LocalizedStringResource("Can't prepare storage for recordings.")
    }
    RecordingState.setRecording(false)
    openWatch = Task { [weak self] in
      let changes = Observations<Bool, Never>.untilFinished {
        guard let self else { return .finish }
        return .next(self.screen.isRecordingOpen)
      }
      for await isOpen in changes {
        RecordingState.setRecording(isOpen)
      }
    }
    guard let link, let recorder else { return }
    Task { [weak self] in
      for await progress in link.sender.progressUpdates {
        self?.show(progress)
      }
    }
    Task { [weak self] in
      for await level in levels {
        self?.inputLevel = level
      }
    }
    Task { [weak self] in
      for await alert in raisedAlerts {
        self?.follow(alert)
      }
    }
    preparation = Task {
      do {
        try await recorder.recoverStoredRecordings()
      } catch {
        Logger(category: "RecordingModel").error(
          "Stored Recordings were not recovered: \(error)")
      }
      link.activate()
    }
    commandWatch = Task { [weak self] in
      for await command in RecordingCommands.stream {
        await self?.handle(command)
      }
    }
    interruptionWatch = Task { [weak self] in
      let deactivations = NotificationCenter.default.notifications(
        named: AVAudioSession.didBecomeInactiveNotification)
      for await notification in deactivations {
        let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
        guard (context as? AVAudioSession.DeactivationContext)?.source == .system else { continue }
        await self?.recorder?.interrupt()
      }
    }
  }

  /// Asks the iPhone to delete a Note the Wearer deleted here.
  func requestDeletion(noteID: UUID) {
    link?.requestDeletion(noteID: noteID)
  }

  /// Asks the iPhone to deliver a Note to a Destination, such as Reminders.
  func requestDelivery(noteID: UUID, destination: DestinationID) {
    link?.requestDelivery(DeliveryRequest(noteID: noteID, destination: destination))
  }

  /// Sends the Wearer's question about a Note to the iPhone.
  func sendQuestion(_ question: Question) -> Bool {
    link?.sendQuestion(question) ?? false
  }

  /// Asks the iPhone to retry a failed Note.
  func requestRetry(noteID: UUID) {
    link?.requestRetry(noteID: noteID)
  }

  private func show(_ progress: SyncProgress) {
    if latestNoteID == nil { latestNoteID = progress.noteID }
    guard progress.noteID == latestNoteID else { return }
    sync = progress
  }

  /// Carries out what a Control, the Action button or the complication asked for.
  func handle(_ command: RecordingCommand) async {
    await preparation?.value
    switch command {
    case .start(let mode): await start(mode: mode)
    case .stop: await stop()
    }
  }

  func start(mode: Mode = .auto) async {
    guard let recorder, screen == .ready else { return }
    guard await AVAudioApplication.requestRecordPermission() else {
      problem = LocalizedStringResource("Allow microphone access in Settings to record.")
      return
    }
    do {
      let noteID = try await recorder.start(mode: mode)
      latestNoteID = noteID
      self.mode = mode
      sync = link?.sender.progress(noteID: noteID)
      problem = nil
      notice = nil
      markCount = 0
      explainsEtiquette = RecordingNotice.explainsEtiquette(before: mode)
      screen = .recording(startedAt: .now)
      watchBattery()
      RecordingHaptic.start.play()
      askForNotifications()
    } catch {
      problem = LocalizedStringResource("Recording couldn't start.")
    }
  }

  /// Asks once per launch, after the first Recording starts. The system
  /// shows its alert only the first time, so later asks change nothing.
  private func askForNotifications() {
    guard !notificationsAsked else { return }
    notificationsAsked = true
    #if DEBUG
      // The permission alert covers the screen and cannot be dismissed without the GUI.
      if SilentSource.isAsked { return }
    #endif
    let alerts = alerts
    Task { await alerts.requestAuthorization() }
  }

  /// The Wearer has seen the explanation, however they dismissed it: it is
  /// not shown again.
  func acknowledgeEtiquette() {
    explainsEtiquette = false
    RecordingNotice.acknowledgeEtiquette()
  }

  func stop() async {
    guard let recorder else { return }
    switch screen {
    case .recording(let startedAt):
      await recorder.stop()
      let undoUntil = Date.now.addingTimeInterval(Self.undoSeconds)
      screen = .stopped(startedAt: startedAt, undoUntil: undoUntil)
      RecordingHaptic.stop.play()
      do {
        try await Task.sleep(for: Self.undoWindow)
      } catch {
        return
      }
      if screen == .stopped(startedAt: startedAt, undoUntil: undoUntil) {
        showReady()
      }
    case .paused, .interrupted:
      await recorder.stop()
      RecordingHaptic.stop.play()
      showReady()
    case .ready, .stopped:
      return
    }
  }

  func undo() async {
    guard let recorder, case .stopped(let startedAt, _) = screen else { return }
    if await recorder.undo() {
      screen = .recording(startedAt: startedAt)
      RecordingHaptic.start.play()
    } else {
      showReady()
    }
  }

  func mark() async {
    guard let recorder, case .recording = screen, await recorder.mark() != nil else { return }
    markCount += 1
    RecordingHaptic.mark.play()
  }

  #if DEBUG
    /// Moves the open Recording's start back, for a screenshot of a long
    /// elapsed time (`-performIntent backdate-hour`).
    func backdate(by interval: TimeInterval) {
      if case .recording(let startedAt) = screen {
        screen = .recording(startedAt: startedAt.addingTimeInterval(-interval))
      }
    }
  #endif

  func pause() async {
    guard let recorder, case .recording(let startedAt) = screen else { return }
    await recorder.pause()
    screen = .paused(elapsed: Date.now.timeIntervalSince(startedAt))
    RecordingHaptic.pause.play()
  }

  /// Continues the Recording after a pause or an interruption. A call that
  /// still holds the microphone makes this fail; the Recording stays
  /// interrupted and the Wearer can try again.
  func resume() async {
    guard let recorder else { return }
    let elapsed: TimeInterval
    switch screen {
    case .paused(let seconds), .interrupted(let seconds): elapsed = seconds
    default: return
    }
    do {
      if try await recorder.resume() {
        problem = nil
        screen = .recording(startedAt: Date.now.addingTimeInterval(-elapsed))
        RecordingHaptic.start.play()
      }
    } catch {
      problem = LocalizedStringResource("Can't resume yet. Try again when the call ends.")
    }
  }

  /// Brings the screen in line with what the Recorder did by itself.
  private func follow(_ alert: RecordingAlert) {
    switch alert {
    case .interrupted:
      switch screen {
      case .recording(let startedAt):
        screen = .interrupted(elapsed: Date.now.timeIntervalSince(startedAt))
      case .paused(let elapsed):
        screen = .interrupted(elapsed: elapsed)
      default:
        break
      }
    case .resumed:
      if case .interrupted(let elapsed) = screen {
        screen = .recording(startedAt: Date.now.addingTimeInterval(-elapsed))
      }
    case .endedPartial:
      notice = LocalizedStringResource("Saved. The interruption ran out, so the Note is partial.")
      showReady()
    case .endedOnLowBattery:
      notice = LocalizedStringResource("Saved. The battery is critically low.")
      showReady()
    }
  }

  private func showReady() {
    batteryWatch?.cancel()
    batteryWatch = nil
    screen = .ready
  }

  /// watchOS has no battery notification, so the level is checked while a
  /// Recording is open.
  private func watchBattery() {
    batteryWatch?.cancel()
    batteryWatch = Task { [weak self] in
      let device = WKInterfaceDevice.current()
      device.isBatteryMonitoringEnabled = true
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: Self.batteryCheckInterval)
        } catch {
          return
        }
        let level = device.batteryLevel
        guard device.batteryState == .unplugged, level >= 0, level <= Self.criticalBatteryLevel
        else { continue }
        await self?.recorder?.criticalBatteryReached()
        return
      }
    }
  }
}
