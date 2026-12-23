import Foundation
import NoteKit
import SwiftData
import os

/// Deleting a Note the Wearer discarded, and remembering it so it stays
/// deleted.
extension NotePipeline {
  /// Deletes a Note the Wearer discarded, with its Recording audio, its
  /// received Chunks and whatever the Engine kept for it, and remembers its
  /// ID so neither a relaunch nor a Chunk the Watch sends again brings it
  /// back. The Watch drops it too.
  public func delete(noteID: UUID) throws {
    if let note = try note(noteID) {
      try removeAudio(of: note)
      modelContext.delete(note)
    }
    if try !wasDeleted(noteID) {
      modelContext.insert(DeletedNote(noteID: noteID, deletedAt: now()))
    }
    try modelContext.save()
    blockedReports[noteID] = nil
    try inbox.remove(noteID: noteID)
    try noteDataRemoved(noteID)
    noteDeleted(noteID)
    watch?.reportDeleted(noteID)
    log.info("Deleted note \(noteID, privacy: .public)")
  }

  func wasDeleted(_ noteID: UUID) throws -> Bool {
    try modelContext.fetchCount(
      FetchDescriptor<DeletedNote>(predicate: #Predicate { $0.noteID == noteID })) > 0
  }
}
