import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import WatchKit

/// Drives the record screen: one tap to start, one tap to stop, then a
/// 3-second Undo; and how far the latest Recording has got to the iPhone.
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
  /// The latest Recording's transfer to the iPhone.
  private(set) var sync: SyncProgress?

  private let recorder: Recorder?
  private let link: WatchChunkLink?
  private var latestNoteID: UUID?

  /// - Parameter summaryArrived: Called with each ready Note the iPhone
  ///   sends over the same session.
  init(summaryArrived: @escaping @Sendable (NoteSummary) -> Void) {
    do {
      let store = try ChunkStore.applicationSupport()
      let link = WatchChunkLink(
        fileLocation: { store.fileURL(for: $0) },
        acknowledge: { try store.acknowledge($0) },
        summaryArrived: summaryArrived
      )
      self.link = link
      recorder = Recorder(
        source: MicrophoneSource(),
        transport: link.sender,
        store: store,
        undoWindow: Self.undoWindow
      )
    } catch {
      link = nil
      recorder = nil
      problem = "Can't prepare storage for recordings."
    }
    guard let link else { return }
    link.activate()
    Task { [weak self] in
      for await progress in link.sender.progressUpdates {
        self?.show(progress)
      }
    }
  }

  /// Asks the iPhone to delete a Note the Wearer deleted here.
  func requestDeletion(noteID: UUID) {
    link?.requestDeletion(noteID: noteID)
  }

  private func show(_ progress: SyncProgress) {
    if latestNoteID == nil { latestNoteID = progress.noteID }
    guard progress.noteID == latestNoteID else { return }
    sync = progress
  }

  func start() async {
    guard let recorder, screen == .ready else { return }
    guard await AVAudioApplication.requestRecordPermission() else {
      problem = "Allow microphone access in Settings to record."
      return
    }
    do {
      let noteID = try await recorder.start(mode: .auto)
      latestNoteID = noteID
      sync = link?.sender.progress(noteID: noteID)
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
