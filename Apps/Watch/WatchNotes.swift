import Foundation
import NoteKit
import Observation
import TransferKit
import os

/// The Notes the iPhone sent this Watch, the three most recent shown on the
/// home screen.
@MainActor @Observable
final class WatchNotes {
  static let recentCount = 3

  private(set) var recent: [WatchNote] = []
  /// A Note the Wearer asked to open from a notification; cleared once shown.
  var openRequest: UUID?
  private(set) var problem: String?
  /// Changes whenever Evidence clips arrive or expire, so views that show a
  /// play control look again.
  private(set) var evidenceRevision = 0
  /// The Evidence clips the iPhone sent; Evidence replays only while they exist.
  let evidence: EvidenceClipStore
  /// Asks the iPhone to delete a Note too; set once the session link exists.
  @ObservationIgnored var requestDeletion: (UUID) -> Void = { _ in }
  /// Asks the iPhone to retry a failed Note; set once the session link exists.
  @ObservationIgnored var requestRetry: (UUID) -> Void = { _ in }

  @ObservationIgnored private let store: WatchNoteStore?
  private let logger = Logger(category: "WatchNotes")

  init() {
    do {
      store = try WatchNoteStore.applicationSupport()
    } catch {
      store = nil
      problem = "Can't open your Notes."
      logger.error("Note store unavailable: \(error)")
    }
    do {
      evidence = try EvidenceClipStore.applicationSupport()
    } catch {
      // Without Application Support nothing is kept; clips land nowhere.
      evidence = EvidenceClipStore(
        directory: FileManager.default.temporaryDirectory.appending(path: "Evidence"))
      logger.error("Evidence store unavailable: \(error)")
    }
    reload()
  }

  /// The clip that replays an Item's Evidence, while the iPhone still has
  /// the Recording audio.
  func evidenceClip(noteID: UUID, item: Int) -> URL? {
    _ = evidenceRevision
    return evidence.clip(for: EvidenceClipKey(noteID: noteID, item: item))
  }

  func evidenceChanged() {
    evidenceRevision += 1
  }

  func received(_ note: WatchNote) {
    do {
      try store?.save(note)
    } catch {
      logger.error("Note \(note.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  /// Asks the iPhone to reprocess a failed Note, and shows it queued until
  /// the iPhone reports where it is.
  func retry(_ note: WatchNote) {
    requestRetry(note.noteID)
    var queued = note
    queued.status = .queued
    received(queued)
  }

  func delete(_ noteID: UUID) {
    do {
      try store?.delete(noteID: noteID)
    } catch {
      logger.error("Note \(noteID, privacy: .public) not deleted: \(error)")
      problem = "The Note couldn't be deleted."
      return
    }
    do {
      try evidence.expire(noteID: noteID)
    } catch {
      logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
    }
    requestDeletion(noteID)
    reload()
    evidenceChanged()
  }

  private func reload() {
    do {
      recent = try store?.recent(Self.recentCount) ?? []
    } catch {
      logger.error("Notes unreadable: \(error)")
      problem = "Can't read your Notes."
    }
  }
}
