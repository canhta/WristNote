import AVFAudio
import CaptureKit
import Foundation
import Observation
import WatchKit

/// Drives the record screen: one tap to start, one tap to stop, then a
/// 3-second Undo.
@MainActor @Observable
final class RecordingModel {
  enum Screen: Equatable {
    case ready
    case recording(startedAt: Date)
    case stopped(startedAt: Date, undoUntil: Date)
  }

  static let undoSeconds: TimeInterval = 3
  static let undoWindow: Duration = .seconds(undoSeconds)

  private(set) var screen: Screen = .ready
  private(set) var problem: String?

  private let recorder: Recorder?

  init() {
    do {
      recorder = Recorder(
        source: MicrophoneSource(),
        transport: ChunkLogTransport(),
        store: try ChunkStore.applicationSupport(),
        undoWindow: Self.undoWindow
      )
    } catch {
      recorder = nil
      problem = "Can't prepare storage for recordings."
    }
  }

  func start() async {
    guard let recorder, screen == .ready else { return }
    guard await AVAudioApplication.requestRecordPermission() else {
      problem = "Allow microphone access in Settings to record."
      return
    }
    do {
      _ = try await recorder.start(mode: .auto)
      problem = nil
      screen = .recording(startedAt: .now)
      WKInterfaceDevice.current().play(.start)
    } catch {
      problem = "Recording couldn't start."
    }
  }

  func stop() async {
    guard let recorder, case .recording(let startedAt) = screen else { return }
    await recorder.stop()
    let undoUntil = Date.now.addingTimeInterval(Self.undoSeconds)
    screen = .stopped(startedAt: startedAt, undoUntil: undoUntil)
    WKInterfaceDevice.current().play(.stop)
    do {
      try await Task.sleep(for: Self.undoWindow)
    } catch {
      return
    }
    if screen == .stopped(startedAt: startedAt, undoUntil: undoUntil) {
      screen = .ready
    }
  }

  func undo() async {
    guard let recorder, case .stopped(let startedAt, _) = screen else { return }
    if await recorder.undo() {
      screen = .recording(startedAt: startedAt)
      WKInterfaceDevice.current().play(.start)
    } else {
      screen = .ready
    }
  }
}
