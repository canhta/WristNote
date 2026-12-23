import Foundation
import Observation

/// How far the latest Recording has got to the iPhone: the one started last,
/// or at launch the first one still on its way.
@MainActor @Observable
public final class RecordingSync {
  public private(set) var latest: SyncProgress?
  @ObservationIgnored private var noteID: UUID?
  @ObservationIgnored private let sender: ChunkSender

  public init(sender: ChunkSender) {
    self.sender = sender
    let updates = sender.progressUpdates
    Task { [weak self] in
      for await progress in updates {
        self?.show(progress)
      }
    }
  }

  /// The Recording with this Note just started: its progress is the one shown.
  public func follow(noteID: UUID) {
    self.noteID = noteID
    latest = sender.progress(noteID: noteID)
  }

  private func show(_ progress: SyncProgress) {
    if noteID == nil { noteID = progress.noteID }
    guard progress.noteID == noteID else { return }
    latest = progress
  }
}
