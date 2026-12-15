import Foundation
import NoteKit
import SwiftData
import os

/// Audio retention: deleting the Recording audio of ready Notes whose
/// retention period is over.
extension NotePipeline {
  /// Deletes the audio, received Chunks and kept Engine replies of every
  /// ready Note whose retention period is over. A Note that is queued, processing or failed
  /// keeps its audio, whatever the choice: it may still be needed.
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
        let hadAudio = note.recording?.hasAudio == true
        try removeAudio(of: note)
        try inbox.remove(noteID: note.id)
        try keptReplies?.remove(noteID: note.id)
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
