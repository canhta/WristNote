import Foundation
import NoteKit
import SwiftData

/// Queued Notes: waiting for an Engine or for their backoff, and the
/// Wearer's Retry of a failed Note.
extension NotePipeline {
  /// Runs the Engine on every queued Note that is not waiting out a backoff:
  /// Recordings that arrived before the Wearer set up an Engine, and Notes
  /// whose retry time has come.
  public func processQueuedNotes() async throws {
    let now = now()
    for note in try queuedNotes() where note.retryAt.map({ $0 <= now }) ?? true {
      try await makeNote(note.id)
    }
  }

  /// When the next queued Note is due for another attempt; nil when none is
  /// waiting on a clock.
  public func nextRetryDate() throws -> Date? {
    try queuedNotes().compactMap(\.retryAt).min()
  }

  /// Reprocesses a failed Note from its stored audio, or from its received
  /// Chunks when it failed before the audio was assembled, with a fresh set
  /// of attempts. Does nothing for a Note that is not failed.
  public func retry(noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .failed else { return }
    note.failedAttempts = 0
    note.retryAt = nil
    if let recording = note.recording, recording.hasAudio,
      FileManager.default.fileExists(
        atPath: audioDirectory.appending(path: recording.audioFileName).path(percentEncoded: false))
    {
      note.status = .queued
      try modelContext.save()
      try await makeNote(noteID)
    } else {
      note.status = .syncing
      try modelContext.save()
      try await process(noteID)
    }
  }

  func queuedNotes() throws -> [Note] {
    let queued = NoteStatus.queued.rawValue
    return try modelContext.fetch(
      FetchDescriptor<Note>(
        predicate: #Predicate { $0.statusName == queued },
        sortBy: [SortDescriptor(\.recordedAt)]
      ))
  }
}
