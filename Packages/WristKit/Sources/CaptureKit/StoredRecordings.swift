import Foundation
import NoteKit
import TransferKit
import os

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
  /// `isResumed` says will be carried on is left open.
  func recover(
    sendingTo transport: any ChunkTransport, isResumed: (RecordingJournal) -> Bool = { _ in false }
  ) throws {
    for var journal in try store.journals() where journal.isFinished || !isResumed(journal) {
      if !journal.isFinished {
        endOpenChunk(of: &journal)
        logger.notice(
          "Recording \(journal.recording.noteID, privacy: .public) ended partial after a relaunch")
      }
      _ = sealPending(in: &journal)
    }
    for chunk in try store.unacknowledgedChunks(logger: logger) {
      transport.send(chunk)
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
