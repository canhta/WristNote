import AVFAudio
import CaptureKit
import EngineKit
import Foundation
import NoteKit
import TransferKit
import UserNotifications
import os

/// The iPhone's record screen: the `RecordingSession`, as on the Watch. The
/// Recorder writes the audio as Chunks to disk as it goes and hands each to
/// the iPhone's own pipeline, which makes the Note as it does from Watch
/// Chunks; a Recording the app's death cut short is recovered as a partial
/// Note at the next launch. The words are written down on this iPhone as they
/// are heard (ADR-0015). The Live Activity follows the screen, and its
/// buttons come back here.
enum PhoneRecording {
  private static let logger = Logger(category: "PhoneRecording")

  /// - Parameters:
  ///   - receive: Hands a closed Chunk to the Note pipeline
  ///     (`LocalChunkTransport.Receive`).
  ///   - waiting: Called when the pipeline has no room for a Recording's
  ///     Chunks, and when it has taken them (`LocalChunkTransport`).
  ///   - playback: The player of Recordings, silent while one is made.
  ///   - watch: Where the Wearer's etiquette Got it goes, so the Watch does
  ///     not ask again.
  @MainActor static func session(
    receive: @escaping LocalChunkTransport.Receive,
    waiting: @escaping @Sendable (UUID, Bool) -> Void, playback: any Playback,
    watch: WatchOutbox
  ) -> RecordingSession {
    let store: ChunkStore?
    do {
      store = ChunkStore(directory: try PhoneStorage.recordings())
    } catch {
      store = nil
      logger.error("iPhone Recordings can't be saved: \(error)")
    }
    #if DEBUG
      let silent = DebugLaunch.current.isMicrophoneSilent
      let source: any AudioSource = silent ? SilentSource() : MicrophoneSource()
      let startSound: (any StartSound)? = silent ? nil : AudibleStartSound()
      let liveTranscriber: @MainActor () -> any LiveTranscriber = {
        silent ? FixtureLiveTranscriber() : Self.liveTranscriber()
      }
    #else
      let source: any AudioSource = MicrophoneSource()
      let startSound: (any StartSound)? = AudibleStartSound()
      let liveTranscriber = Self.liveTranscriber
    #endif
    let session = RecordingSession(
      source: source,
      recordedOn: .iPhone,
      transport: LocalChunkTransport(
        receive: receive, waiting: waiting, acknowledge: { try store?.acknowledge($0) }),
      store: store,
      alerts: PhoneRecordingAlerts(),
      startSound: startSound,
      playback: playback,
      feedback: PhoneRecordingFeedback(),
      liveTranscriber: liveTranscriber,
      microphoneAllowed: { await microphoneAllowed() },
      shareEtiquetteAcknowledgement: { watch.sendEtiquetteAcknowledgement() }
    )
    Task { [weak session] in
      for await command in PhoneRecordingCommands.stream {
        switch command {
        case .pause: await session?.pause()
        case .resume: await session?.resume()
        // From the Lock Screen there is no Undo to see, so the Recording ends.
        case .stop: await session?.stop()
        }
      }
    }
    return session
  }

  /// Hears the language the Wearer speaks, as they last chose it.
  @MainActor private static func liveTranscriber() -> any LiveTranscriber {
    SpeechLiveTranscriber(language: EngineSettings.stored().spokenLanguage)
  }

  private static func microphoneAllowed() async -> Bool {
    #if DEBUG
      // The silent source never opens the microphone, and the permission
      // alert would cover the screen in simulator runs.
      if DebugLaunch.current.isMicrophoneSilent { return true }
    #endif
    return await AVAudioApplication.requestRecordPermission()
  }
}

/// What the iPhone adds to the `RecordingSession`: the Live Activity, which
/// follows the screen, and the notification permission.
@MainActor final class PhoneRecordingFeedback: RecordingFeedback {
  private let activity = RecordingActivityController()
  private static let logger = Logger(category: "PhoneRecording")

  func acted(_ action: RecordingSession.Action) {}

  func screenChanged(
    from old: RecordingSession.Screen, to new: RecordingSession.Screen, mode: Mode
  ) {
    switch (old, new) {
    case (.ready, .recording), (.stopped, .recording):
      // Start and Undo are on the app's screen, so the app is in the foreground.
      activity.start(mode: mode, glance: Self.glance(new))
    case (_, .stopped), (_, .ready):
      // The task is over the moment the Wearer stops (HIG, Live Activities).
      activity.end()
    default:
      activity.update(Self.glance(new))
    }
  }

  /// An interruption tells the Wearer with a notification.
  func askForNotifications() async {
    #if DEBUG
      if DebugLaunch.current.isMicrophoneSilent { return }
    #endif
    do {
      _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
    } catch {
      Self.logger.error("Notification authorization failed: \(error)")
    }
  }

  /// What the Live Activity shows for the screen.
  private static func glance(_ screen: RecordingSession.Screen) -> RecordingGlance {
    switch screen {
    case .recording(let startedAt):
      RecordingGlance(phase: .recording, timerStart: startedAt)
    case .notSaving(let elapsed):
      RecordingGlance(phase: .notSaving, recordedMilliseconds: Int(elapsed * 1000))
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
/// notification where they must act or should know. The `RecordingSession`
/// follows the same alerts on screen.
struct PhoneRecordingAlerts: RecordingAlerts {

  func raise(_ alert: RecordingAlert) {
    switch alert {
    case .interrupted(let noteID):
      post(
        id: noteID, title: String(localized: "Recording interrupted"),
        body: String(localized: "Tap to resume within 15 minutes."))
    case .notSaving(let noteID):
      post(
        id: noteID, title: String(localized: "Recording isn’t saving"),
        body: String(localized: "Free up storage on your iPhone."))
    case .resumed(let noteID), .savingAgain(let noteID), .endedMissingAudio(let noteID),
      .savedAfterWaiting(let noteID, _):
      UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [
        noteID.uuidString
      ])
    case .endedPartial(let noteID):
      post(
        id: noteID, title: String(localized: "Recording saved"),
        body: String(localized: "Interrupted too long. The Note is partial."))
    case .endedOnLowBattery, .waitingToSave:
      break
    }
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
