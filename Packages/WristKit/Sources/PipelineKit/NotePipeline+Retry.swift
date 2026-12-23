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
    let due = try queuedNotes().filter { $0.retryAt.map { $0 <= now } ?? true }.map(\.id)
    await forEach(due, "Making queued") { try await makeNote($0) }
  }

  /// Once the Wearer has saved a key or a stage has become able to run:
  /// makes again every failed Note whose key OpenAI refused, since the key
  /// may be new, then the queued Notes.
  public func engineBecameReady() async throws {
    let refused = try failedNotes().filter { $0.problem == .keyProblem }.map(\.id)
    await forEach(refused, "Retrying") { try await retry(noteID: $0) }
    try await processQueuedNotes()
  }

  /// Runs the Engine on every queued Note that waits for the network now
  /// that it is back, without waiting out their backoff, and on every other
  /// queued Note that is due. A Note queued for a busy service keeps its
  /// backoff.
  public func networkReturned() async throws {
    let now = now()
    let due = try queuedNotes().filter {
      $0.waitsForNetwork || ($0.retryAt.map { $0 <= now } ?? true)
    }.map(\.id)
    await forEach(due, "Making queued") { try await makeNote($0) }
  }

  /// When a background task that runs only with a network should next try
  /// the queued Notes: now for a Note that waits for the network, the end of
  /// its backoff for a Note that waits for a busy service. Nil when no Note
  /// waits on either, such as one that waits for the Wearer to set up an
  /// Engine.
  public func backgroundRetryDate() throws -> Date? {
    let now = now()
    return try queuedNotes().compactMap { note in
      note.waitsForNetwork ? now : note.retryAt
    }.min()
  }

  /// When the next queued Note is due for another attempt; nil when none is
  /// waiting on a clock.
  public func nextRetryDate() throws -> Date? {
    try queuedNotes().compactMap(\.retryAt).min()
  }

  /// Reprocesses a failed Note, or tries a waiting one now, from its stored
  /// audio, or from its received Chunks when it failed before the audio was
  /// assembled, with a fresh set of attempts. Does nothing for any other Note.
  public func retry(noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .failed || note.status == .queued
    else { return }
    note.failedAttempts = 0
    note.retryAt = nil
    note.waitsForNetwork = false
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

  func queuedNotes() throws -> [Note] { try notes(.queued) }

  private func failedNotes() throws -> [Note] { try notes(.failed) }

  private func notes(_ status: NoteStatus) throws -> [Note] {
    let name = status.rawValue
    return try modelContext.fetch(
      FetchDescriptor<Note>(
        predicate: #Predicate { $0.statusName == name },
        sortBy: [SortDescriptor(\.recordedAt)]
      ))
  }
}
