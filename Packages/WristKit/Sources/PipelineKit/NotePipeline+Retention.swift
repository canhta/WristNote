import Foundation
import NoteKit
import SwiftData
import os

/// Audio retention: deleting the Recording audio of ready Notes whose
/// retention period is over.
extension NotePipeline {
  /// Deletes the audio, received Chunks and whatever the Engine kept of
  /// every ready Note whose retention period is over. A Note that is queued,
  /// processing or failed keeps its audio, whatever the choice: it may still
  /// be needed. So does a Note still being delivered, whose Evidence clips are
  /// cut from it, and one with a received Chunk that is not in it yet: the
  /// Watch no longer has that audio. A Recording still missing Chunks keeps
  /// its audio until `AudioRetention.incompleteRecordingPeriod` after it was
  /// recorded, so they can make the Note whole. One in which nothing was heard
  /// keeps it until the Wearer deletes the Note.
  public func enforceRetention() throws {
    let policy = retention()
    let now = now()
    let ready = NoteStatus.ready.rawValue
    let notes = try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == ready }))
    for note in notes where !note.isDeliveryPending && !note.heardNothing {
      guard let processedAt = note.processedAt,
        policy.isExpired(processedAt: processedAt, now: now)
      else { continue }
      do {
        let received = try inbox.progress(noteID: note.id)?.receivedSequences ?? []
        let inNote = note.recording?.chunkSequences ?? []
        guard Set(received).isSubset(of: inNote) else {
          log.notice("Audio of note \(note.id, privacy: .public) kept: a Chunk is not in the Note")
          continue
        }
        if let recording = note.recording, recording.hasAudio {
          let keptUntil = note.recordedAt.addingTimeInterval(
            AudioRetention.incompleteRecordingPeriod)
          guard !recording.isIncomplete || now >= keptUntil else { continue }
          try removeAudio(of: note)
          audioRemoved(note.id)
          // Stored before a Chunk goes: from here on, one that arrives is
          // known to have come too late for this Note.
          try modelContext.save()
        }
        try noteDataRemoved(note.id)
        // By sequence: the transport may store another Chunk at any moment.
        try inbox.remove(inNote, ofNote: note.id)
      } catch {
        // The audio stays, and the next sweep tries again.
        log.error("Audio of note \(note.id, privacy: .public) was not deleted")
      }
    }
  }

  func removeAudio(of note: Note) throws {
    guard let recording = note.recording, recording.hasAudio else { return }
    let audio = audioDirectory.appending(path: recording.audioFileName)
    if FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: audio)
    }
    recording.audioFileName = ""
    log.info("Deleted audio of note \(note.id, privacy: .public)")
  }
}
