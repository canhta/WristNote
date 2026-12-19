import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import UserNotifications
import os

/// Drives the iPhone's record screen, the Watch's `RecordingModel` on the
/// iPhone: one tap to start, Stop then a 3-second Undo, Pause, Mark, and
/// Resume after an interruption. The Recorder writes the audio as Chunks to
/// disk as it goes and hands each to the iPhone's own pipeline, which makes
/// the Note as it does from Watch Chunks; a Recording the app's death cut
/// short is recovered as a partial Note at the next launch. The Live Activity
/// follows the screen, and its buttons come back here.
@MainActor @Observable
final class PhoneRecordingModel {
  enum Screen: Equatable {
    case ready
    /// `startedAt` is moved forward by every pause, so a live timer shows recorded time only.
    case recording(startedAt: Date)
    case stopped(startedAt: Date, undoUntil: Date)
    case paused(elapsed: TimeInterval)
    case interrupted(elapsed: TimeInterval)

    /// A Recording is open: the record screen stays up.
    var isRecordingOpen: Bool { self != .ready }
  }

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
  /// How loud the microphone hears the Wearer, 0 to 1, while recording.
  private(set) var inputLevel: Double = 0

  private let recorder: Recorder?
  private let activity = RecordingActivityController()
  private var notificationsAsked = false
  private var preparation: Task<Void, Never>?
  private var watches: [Task<Void, Never>] = []
  private static let logger = Logger(category: "PhoneRecordingModel")

  /// - Parameter receive: Hands a closed Chunk to the Note pipeline and
  ///   returns once it is stored.
  init(receive: @escaping @Sendable (Chunk) async throws -> Void) {
    let (raisedAlerts, raise) = AsyncStream.makeStream(of: RecordingAlert.self)
    let (levels, reportLevel) = AsyncStream.makeStream(
      of: Double.self, bufferingPolicy: .bufferingNewest(1))
    do {
      let store = ChunkStore(directory: try PhoneStorage.recordings())
      #if DEBUG
        let silent = SilentSource.isAsked
        let source: any AudioSource = silent ? SilentSource() : MicrophoneSource()
        let startSound: (any StartSound)? = silent ? nil : AudibleStartSound()
      #else
        let source: any AudioSource = MicrophoneSource()
        let startSound: (any StartSound)? = AudibleStartSound()
      #endif
      let recorder = Recorder(
        source: source,
        recordedOn: .iPhone,
        transport: LocalChunkTransport(
          receive: receive, acknowledge: { try store.acknowledge($0) }),
        store: store,
        alerts: PhoneRecordingAlerts { raise.yield($0) },
        startSound: startSound,
        playsStartSound: { RecordingNotice.playsStartSound() },
        undoWindow: Self.undoWindow,
        inputLevel: { reportLevel.yield($0) }
      )
      self.recorder = recorder
      preparation = Task {
        do {
          try await recorder.recoverStoredRecordings()
        } catch {
          Self.logger.error("Stored iPhone Recordings were not recovered: \(error)")
        }
      }
    } catch {
      recorder = nil
      problem = LocalizedStringResource("Can't prepare storage for recordings.")
      return
    }
    watches = [
      Task { [weak self] in
        for await level in levels { self?.inputLevel = level }
      },
      Task { [weak self] in
        for await alert in raisedAlerts { self?.follow(alert) }
      },
      Task { [weak self] in
        for await command in PhoneRecordingCommands.stream { await self?.handle(command) }
      },
      Task { [weak self] in
        // A call or Siri deactivates the session (iOS 27 replaces the
        // interruption notification with these).
        let deactivations = NotificationCenter.default.notifications(
          named: AVAudioSession.didBecomeInactiveNotification)
        for await notification in deactivations {
          let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
          guard (context as? AVAudioSession.DeactivationContext)?.source == .system else {
            continue
          }
          await self?.recorder?.interrupt()
        }
      },
    ]
  }

  /// What a Live Activity button asked for.
  func handle(_ command: PhoneRecordingCommand) async {
    switch command {
    case .pause: await pause()
    case .resume: await resume()
    case .stop:
      // From the Lock Screen there is no Undo to see, so the Recording ends.
      await stop()
    }
  }

  func start(mode: Mode = .auto) async {
    guard let recorder, screen == .ready else { return }
    await preparation?.value
    guard await Self.microphoneAllowed() else {
      problem = LocalizedStringResource("Allow microphone access in Settings to record.")
      return
    }
    do {
      _ = try await recorder.start(mode: mode)
      let startedAt = Date.now
      self.mode = mode
      problem = nil
      notice = nil
      markCount = 0
      explainsEtiquette = RecordingNotice.explainsEtiquette(before: mode)
      screen = .recording(startedAt: startedAt)
      activity.start(mode: mode, glance: glance)
      askForNotifications()
    } catch {
      problem = LocalizedStringResource("Recording couldn't start.")
    }
  }

  private static func microphoneAllowed() async -> Bool {
    #if DEBUG
      // The silent source never opens the microphone, and the permission
      // alert would cover the screen in simulator runs.
      if SilentSource.isAsked { return true }
    #endif
    return await AVAudioApplication.requestRecordPermission()
  }

  /// Asks once per launch, after the first Recording starts: an interruption
  /// tells the Wearer with a notification.
  private func askForNotifications() {
    guard !notificationsAsked else { return }
    notificationsAsked = true
    #if DEBUG
      if SilentSource.isAsked { return }
    #endif
    Task {
      do {
        _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
          .alert, .sound,
        ])
      } catch {
        Self.logger.error("Notification authorization failed: \(error)")
      }
    }
  }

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
      // The task is over the moment the Wearer stops (HIG, Live Activities).
      activity.end()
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
      showReady()
    case .ready, .stopped:
      return
    }
  }

  func undo() async {
    guard let recorder, case .stopped(let startedAt, _) = screen else { return }
    if await recorder.undo() {
      screen = .recording(startedAt: startedAt)
      // Undo is on the app's screen, so the app is in the foreground.
      activity.start(mode: mode, glance: glance)
    } else {
      showReady()
    }
  }

  func mark() async {
    guard let recorder, case .recording = screen, await recorder.mark() != nil else { return }
    markCount += 1
  }

  func pause() async {
    guard let recorder, case .recording(let startedAt) = screen else { return }
    await recorder.pause()
    screen = .paused(elapsed: Date.now.timeIntervalSince(startedAt))
    activity.update(glance)
  }

  /// Continues after a pause or an interruption. A call that still holds the
  /// microphone makes this fail; the Recording stays interrupted.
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
        activity.update(glance)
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
      activity.update(glance)
    case .resumed:
      if case .interrupted(let elapsed) = screen {
        screen = .recording(startedAt: Date.now.addingTimeInterval(-elapsed))
        activity.update(glance)
      }
    case .endedPartial:
      notice = LocalizedStringResource("Saved. The interruption ran out, so the Note is partial.")
      showReady()
    case .endedOnLowBattery:
      showReady()
    }
  }

  private func showReady() {
    screen = .ready
    activity.end()
  }

  /// What the Live Activity shows for the screen.
  private var glance: RecordingGlance {
    switch screen {
    case .recording(let startedAt):
      RecordingGlance(phase: .recording, timerStart: startedAt)
    case .paused(let elapsed):
      RecordingGlance(phase: .paused, recordedMilliseconds: Int(elapsed * 1000))
    case .interrupted(let elapsed):
      RecordingGlance(phase: .interrupted, recordedMilliseconds: Int(elapsed * 1000))
    case .stopped, .ready:
      RecordingGlance(phase: .processing)
    }
  }
}

/// Tells the Wearer what happened to an iPhone Recording they may not be
/// looking at, such as with the iPhone locked in a meeting: a local
/// notification where they must act or should know. `onChange` lets the
/// screen follow what the Recorder did by itself.
struct PhoneRecordingAlerts: RecordingAlerts {
  let onChange: @Sendable (RecordingAlert) -> Void

  func raise(_ alert: RecordingAlert) {
    switch alert {
    case .interrupted(let noteID):
      post(
        id: noteID, title: String(localized: "Recording interrupted"),
        body: String(localized: "Tap to resume. It ends as a partial Note in 15 minutes."))
    case .resumed(let noteID):
      UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [
        noteID.uuidString
      ])
    case .endedPartial(let noteID):
      post(
        id: noteID, title: String(localized: "Recording saved"),
        body: String(localized: "It was interrupted, so the Note is partial."))
    case .endedOnLowBattery:
      break
    }
    onChange(alert)
  }

  private func post(id noteID: UUID, title: String, body: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let request = UNNotificationRequest(
      identifier: noteID.uuidString, content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request) { error in
      if let error {
        Logger(category: "PhoneRecordingAlerts").error("Notification was not posted: \(error)")
      }
    }
  }
}
