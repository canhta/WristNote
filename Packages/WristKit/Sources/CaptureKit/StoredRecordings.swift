import Foundation
import NoteKit
import TransferKit
import os

/// An ended Recording that may still have audio to save.
struct UnsavedRecording: Sendable {
  var journal: RecordingJournal
  let isPartial: Bool

  var noteID: UUID { journal.recording.noteID }
  var isSaved: Bool { journal.isFinished && journal.pendingChunks.isEmpty }
}

/// The Recordings a `ChunkStore` holds, whoever made them: how a closed Chunk
/// is sealed (encoded and saved with its journal), and how a relaunch
/// finishes what the app's death cut short. It needs no audio source; the
/// Recorder seals through it while it records.
struct StoredRecordings: Sendable {
  let store: ChunkStore
  let format: ChunkFormat
  private let logger = Logger(category: "StoredRecordings")

  init(store: ChunkStore, format: ChunkFormat = .standard) {
    self.store = store
    self.format = format
  }

  /// After a relaunch: ends every Recording the app's death left open, as
  /// partial, with the audio of the Chunk it was recording as its final
  /// Chunk, seals every closed Chunk whose audio is still only PCM, then
  /// sends every Chunk the iPhone has not acknowledged. The iPhone stores a
  /// Chunk it already has once, so resending is safe. Never while a Recording
  /// is being made into the store: it would be ended too. One that
  /// `isResumed` says will be carried on is left open. Returns those that
  /// could not be saved whole, as with storage full, for `save`.
  func recover(
    sendingTo transport: any ChunkTransport, isResumed: (RecordingJournal) -> Bool = { _ in false }
  ) throws -> [UnsavedRecording] {
    var unsaved: [UnsavedRecording] = []
    for var journal in try store.journals() where journal.isFinished || !isResumed(journal) {
      if !journal.isFinished {
        endOpenChunk(of: &journal)
        logger.notice(
          "Recording \(journal.recording.noteID, privacy: .public) ended partial after a relaunch")
      }
      let isPartial = !journal.isFinished || journal.pendingChunks.contains(where: \.isPartial)
      _ = sealPending(in: &journal)
      let ended = UnsavedRecording(journal: journal, isPartial: isPartial)
      if !ended.isSaved { unsaved.append(ended) }
    }
    for chunk in try store.unacknowledgedChunks(logger: logger) {
      transport.send(chunk)
    }
    return unsaved
  }

  /// Tries again after each `wait` until the Recording is saved. False when
  /// `wait` was cancelled first; a relaunch then takes over.
  @concurrent func save(
    _ recording: UnsavedRecording, sendingTo transport: any ChunkTransport,
    wait: @Sendable () async throws -> Void
  ) async -> Bool {
    var recording = recording
    while !recording.isSaved {
      do {
        try await wait()
      } catch {
        return false
      }
      saveRest(of: &recording, sendingTo: transport)
    }
    logger.notice("Recording \(recording.noteID, privacy: .public) is saved after waiting")
    return true
  }

  /// Seals and sends what an ended Recording still has waiting. One with no
  /// final Chunk, because a pause or an interruption left none open, ends
  /// with a Chunk of no audio, which only carries the final and partial flags.
  func saveRest(of ended: inout UnsavedRecording, sendingTo transport: any ChunkTransport) {
    for sealed in sealPending(in: &ended.journal) {
      transport.send(sealed)
    }
    guard !ended.journal.isFinished else { return }
    do {
      transport.send(try emptyFinalChunk(of: &ended.journal, isPartial: ended.isPartial))
    } catch {
      let noteID = ended.noteID
      logger.fault(
        "Recording \(noteID, privacy: .public) could not write its final Chunk: \(error)")
    }
  }

  /// Ends a Recording the killed app left open. The audio its open Chunk
  /// holds becomes the partial final Chunk, waiting to be sealed; with no
  /// such audio the final Chunk is empty. Either way it keeps the open
  /// Chunk's Marks.
  private func endOpenChunk(of journal: inout RecordingJournal) {
    let key = ChunkKey(noteID: journal.recording.noteID, sequence: journal.nextSequence)
    guard
      FileManager.default.fileExists(
        atPath: store.openFileURL(for: key).path(percentEncoded: false))
    else {
      do {
        _ = try emptyFinalChunk(of: &journal, isPartial: true)
      } catch {
        logger.fault(
          "Recording \(key.noteID, privacy: .public) could not write its final Chunk: \(error)")
      }
      return
    }
    journal.pendingChunks.append(
      PendingChunk(
        sequence: key.sequence, startMilliseconds: journal.endMilliseconds,
        durationMilliseconds: nil, isFinal: true, isPartial: true,
        marks: journal.openChunkMarks))
    journal.nextSequence += 1
    journal.openChunkMarks = []
    journal.isFinished = true
  }

  /// Seals every Chunk of the journal that is waiting, in sequence order,
  /// and returns those sealed. One that fails stays in the journal, which is
  /// saved so a relaunch tries it again.
  func sealPending(in journal: inout RecordingJournal) -> [Chunk] {
    let noteID = journal.recording.noteID
    var sealed: [Chunk] = []
    for pending in journal.pendingChunks {
      var after = journal
      after.pendingChunks.removeAll { $0.sequence == pending.sequence }
      do {
        sealed.append(try seal(pending, journal: after))
        journal = after
      } catch {
        logger.fault(
          "Chunk \(noteID, privacy: .public)/\(pending.sequence) kept as PCM: \(error)")
      }
    }
    if !journal.pendingChunks.isEmpty {
      do {
        try store.save(journal)
      } catch {
        logger.fault(
          "Recording \(noteID, privacy: .public) did not save its waiting Chunks: \(error)")
      }
    }
    return sealed
  }

  /// Encodes a closed Chunk's PCM file, saves its metadata with `journal`,
  /// and only then removes the PCM file. Throws, keeping the PCM file, when
  /// either step fails.
  private func seal(_ pending: PendingChunk, journal: RecordingJournal) throws -> Chunk {
    let key = ChunkKey(noteID: journal.recording.noteID, sequence: pending.sequence)
    let open = store.openFileURL(for: key)
    let audio = store.fileURL(for: key)
    let frames = try ChunkEncoding.encode(open, to: audio, format: format)
    let metadata = ChunkMetadata(
      recording: journal.recording, sequence: pending.sequence,
      startMilliseconds: pending.startMilliseconds,
      durationMilliseconds: pending.durationMilliseconds ?? format.milliseconds(frames: frames),
      isFinal: pending.isFinal, marks: pending.marks, isPartial: pending.isPartial)
    try store.record(closed: metadata, journal: journal)
    discardUnusedFile(open)
    return Chunk(metadata: metadata, file: audio)
  }

  /// Writes and records a final Chunk of no audio at the journal's next
  /// sequence, carrying the Marks of the open Chunk, if any. The journal
  /// moves on only when it is recorded.
  func emptyFinalChunk(
    of journal: inout RecordingJournal, isPartial: Bool
  ) throws -> Chunk {
    let key = ChunkKey(noteID: journal.recording.noteID, sequence: journal.nextSequence)
    let url = try store.prepareFile(for: key)
    try ChunkEncoding.writeEmpty(to: url, format: format)
    let metadata = ChunkMetadata(
      recording: journal.recording, sequence: key.sequence,
      startMilliseconds: journal.endMilliseconds, durationMilliseconds: 0, isFinal: true,
      marks: journal.openChunkMarks, isPartial: isPartial)
    var after = journal
    after.nextSequence += 1
    after.openChunkMarks = []
    after.isFinished = true
    try store.record(closed: metadata, journal: after)
    journal = after
    return Chunk(metadata: metadata, file: url)
  }

  /// Removes an open Chunk's PCM file once it has been encoded, or the empty
  /// first one of a Recording that never started.
  func discardUnusedFile(_ url: URL) {
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      logger.error("Unused Chunk file was not removed: \(error)")
    }
  }
}
