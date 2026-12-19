import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import WatchKit

/// What the Watch adds to the `RecordingSession`: a haptic for each of the
/// Wearer's actions, the Control's recording state, the latest Recording's
/// sync line, and the notification permission.
@MainActor final class WatchRecordingFeedback: RecordingFeedback {
  private let alerts: WatchRecordingAlerts
  private let sync: RecordingSync

  init(alerts: WatchRecordingAlerts, sync: RecordingSync) {
    self.alerts = alerts
    self.sync = sync
    RecordingState.setRecording(false)
  }

  func acted(_ action: RecordingSession.Action) {
    switch action {
    case .started(let noteID):
      sync.follow(noteID: noteID)
      RecordingHaptic.start.play()
    case .undone, .resumed: RecordingHaptic.start.play()
    case .stopped: RecordingHaptic.stop.play()
    case .marked: RecordingHaptic.mark.play()
    case .paused: RecordingHaptic.pause.play()
    }
  }

  func screenChanged(
    from old: RecordingSession.Screen, to new: RecordingSession.Screen, mode: Mode
  ) {
    RecordingState.setRecording(new.isRecordingOpen)
  }

  func askForNotifications() async {
    #if DEBUG
      // The permission alert covers the screen and cannot be dismissed without the GUI.
      if SilentSource.isAsked { return }
    #endif
    await alerts.requestAuthorization()
  }

  /// The Watch microphone, or silence for a simulator run.
  static var source: any AudioSource {
    #if DEBUG
      if SilentSource.isAsked { return SilentSource() }
    #endif
    return MicrophoneSource()
  }

  static var startSound: (any StartSound)? {
    #if DEBUG
      if SilentSource.isAsked { return nil }
    #endif
    return AudibleStartSound()
  }
}

/// The Watch battery: below 5 % and off its charger, a Recording ends by
/// itself. watchOS has no battery notification, so the session looks.
@MainActor struct WatchBattery: BatteryGauge {
  static let criticalLevel: Float = 0.05

  init() {
    WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
  }

  var isCritical: Bool {
    let device = WKInterfaceDevice.current()
    let level = device.batteryLevel
    return device.batteryState == .unplugged && level >= 0 && level <= Self.criticalLevel
  }
}

/// How far the latest Recording has got to the iPhone: the one started last,
/// or at launch the first one still on its way.
@MainActor @Observable
final class RecordingSync {
  private(set) var latest: SyncProgress?
  @ObservationIgnored private var noteID: UUID?
  @ObservationIgnored private let sender: ChunkSender

  init(sender: ChunkSender) {
    self.sender = sender
    Task { [weak self] in
      for await progress in sender.progressUpdates {
        self?.show(progress)
      }
    }
  }

  func follow(noteID: UUID) {
    self.noteID = noteID
    latest = sender.progress(noteID: noteID)
  }

  private func show(_ progress: SyncProgress) {
    if noteID == nil { noteID = progress.noteID }
    guard progress.noteID == noteID else { return }
    latest = progress
  }
}
