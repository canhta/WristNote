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
  /// be needed. So does a Note with a received Chunk that is not in it, such
  /// as one that arrived too late: the Watch no longer has that audio.
  public func enforceRetention() throws {
    let policy = retention()
    let now = now()
    let ready = NoteStatus.ready.rawValue
    let notes = try modelContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.statusName == ready }))
    for note in notes {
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
        let hadAudio = note.recording?.hasAudio == true
        try removeAudio(of: note)
        try noteDataRemoved(note.id)
        // By sequence: the transport may store another Chunk at any moment.
        try inbox.remove(inNote, ofNote: note.id)
        if hadAudio { audioRemoved(note.id) }
      } catch {
        // The audio stays, and the next sweep tries again.
        log.error("Audio of note \(note.id, privacy: .public) was not deleted")
      }
    }
    try modelContext.save()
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
