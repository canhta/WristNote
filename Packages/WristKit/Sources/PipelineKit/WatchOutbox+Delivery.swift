import DestinationKit
import Foundation
import NoteKit
import TransferKit
import os

/// The pipeline's `WatchDelivery` through the iPhone's one outbox: a ready
/// Note goes with a clip of each Item's and flagged Mark's Evidence, since the
/// Watch holds no Recording audio. The Note's notification is the
/// `NoteNotifier`'s.
extension WatchOutbox: WatchDelivery {
  public func send(_ note: Delivery) async {
    guard send(WatchNote(note)) else { return }
    sendEvidenceClips(of: note)
  }

  public func report(_ status: WatchNote) {
    send(status)
  }

  public func report(_ result: DeliveryResult) {
    send(result)
  }

  public func reportDeleted(_ noteID: UUID) {
    sendDeletion(of: noteID)
  }

  /// Cuts each Item's and flagged Mark's Evidence from the Recording and
  /// sends it. A clip that cannot be cut is skipped: the entry still shows,
  /// without replay.
  private func sendEvidenceClips(of note: Delivery) {
    guard let evidence = note.evidence else { return }
    for (item, replay) in evidence.replays.sorted(by: { $0.key < $1.key }) {
      let clip = FileManager.default.temporaryDirectory
        .appending(path: "\(note.noteID.uuidString)-\(item).m4a")
      do {
        try replay.writeClip(from: evidence.audio, to: clip)
        try StoragePolicy.protect(clip)
        send(clip: clip, as: EvidenceClipKey(noteID: note.noteID, item: item))
      } catch {
        Logger(category: "WatchDelivery").error(
          "Evidence clip \(item) of note \(note.noteID, privacy: .public) not sent: \(error)")
      }
    }
  }
}
