import Foundation
import NoteKit
import Observation
import os

/// The Notes the iPhone sent this Watch, the three most recent shown on the
/// home screen.
@MainActor @Observable
final class WatchNotes {
  static let recentCount = 3

  private(set) var recent: [NoteSummary] = []
  /// A Note the Wearer asked to open from a notification; cleared once shown.
  var openRequest: UUID?
  private(set) var problem: String?
  /// Asks the iPhone to delete a Note too; set once the session link exists.
  @ObservationIgnored var requestDeletion: (UUID) -> Void = { _ in }
  /// Asks the iPhone to retry a failed Note; set once the session link exists.
  @ObservationIgnored var requestRetry: (UUID) -> Void = { _ in }

  @ObservationIgnored private let store: NoteSummaryStore?
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "WatchNotes")

  init() {
    do {
      store = try NoteSummaryStore.applicationSupport()
    } catch {
      store = nil
      problem = "Can't open your Notes."
      logger.error("Note store unavailable: \(error)")
    }
    reload()
  }

  func received(_ summary: NoteSummary) {
    do {
      try store?.save(summary)
    } catch {
      logger.error("Note \(summary.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  /// Asks the iPhone to reprocess a failed Note, and shows it queued until
  /// the iPhone reports where it is.
  func retry(_ summary: NoteSummary) {
    requestRetry(summary.noteID)
    var queued = summary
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
    requestDeletion(noteID)
    reload()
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
