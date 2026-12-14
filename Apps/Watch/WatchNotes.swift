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
  /// Notes that are queued, processing or failed, newest first.
  private(set) var inFlight: [NoteStatusUpdate] = []
  /// A Note the Wearer asked to open from a notification; cleared once shown.
  var openRequest: UUID?
  private(set) var problem: String?
  /// Asks the iPhone to delete a Note too; set once the session link exists.
  @ObservationIgnored var requestDeletion: (UUID) -> Void = { _ in }

  @ObservationIgnored private let store: NoteSummaryStore?
  @ObservationIgnored private let statuses: NoteStatusStore?
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "WatchNotes")

  init() {
    do {
      let notes = try NoteSummaryStore.applicationSupport()
      let statuses = try NoteStatusStore.applicationSupport()
      store = notes
      self.statuses = statuses
    } catch {
      store = nil
      statuses = nil
      problem = "Can't open your Notes."
      logger.error("Note store unavailable: \(error)")
    }
    reload()
  }

  func received(_ summary: NoteSummary) {
    do {
      try store?.save(summary)
      try statuses?.remove(noteID: summary.noteID)
    } catch {
      logger.error("Note \(summary.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  /// Where a Note that is not ready has got to.
  func received(_ update: NoteStatusUpdate) {
    do {
      try statuses?.apply(update)
    } catch {
      logger.error("Status of note \(update.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  func delete(_ noteID: UUID) {
    do {
      try store?.delete(noteID: noteID)
      try statuses?.remove(noteID: noteID)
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
      inFlight = try statuses?.all() ?? []
    } catch {
      logger.error("Notes unreadable: \(error)")
      problem = "Can't read your Notes."
    }
  }
}
