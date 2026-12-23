import Foundation
import NoteKit
import TransferKit
import os

/// What the Watch remembers about one Recording while its Chunks are on the
/// way, so a relaunch can finish it and resend what has no receipt.
struct RecordingJournal: Codable, Equatable {
  let recording: RecordingStart
  /// The sequence the Recording's next Chunk will have.
  var nextSequence = 0
  /// Where the next Chunk starts, in milliseconds from the start of the Recording.
  var endMilliseconds = 0
  /// The final Chunk has been closed.
  var isFinished = false
  /// The Marks in the Chunk being recorded, in milliseconds from the start of
  /// the Recording, so they survive the app being killed with its audio.
  var openChunkMarks: [Int] = []
  /// Closed Chunks whose audio is still only in their PCM file, because
  /// encoding or recording them failed; each is tried again later.
  var pendingChunks: [PendingChunk] = []
  /// The file number of the app's own copy of the file being imported: while
  /// that copy is there, a relaunch reads on from it. Not its name, which
  /// the system gives again to a later file.
  var sharedFile: Int?
  /// How often a relaunch read on without closing another Chunk.
  var resumesWithoutProgress = 0
}

/// A closed Chunk that is not sealed yet: its audio is in its PCM file, and
/// this is what its metadata will say.
struct PendingChunk: Codable, Equatable {
  let sequence: Int
  let startMilliseconds: Int
  /// Nil for the audio a killed app left behind, whose length is known only
  /// once it is encoded.
  let durationMilliseconds: Int?
  let isFinal: Bool
  let isPartial: Bool
  let marks: [Int]
}

/// The Watch's on-disk home for Chunks that the iPhone has not yet
/// acknowledged. Paths depend only on Note ID and sequence, so an
/// acknowledgement still finds its file after the app relaunches.
///
/// Each closed Chunk has its metadata saved next to its audio, and each
/// Recording keeps a journal, so a relaunch knows which Chunks still need
/// sending and which Recordings were cut short. The Chunk being recorded is
/// written to its own readable file, so a relaunch keeps its audio too.
public struct ChunkStore: Sendable {
  public let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// `Application Support/Chunks` in the app's container.
  public static func applicationSupport() throws -> ChunkStore {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return ChunkStore(directory: base.appending(path: "Chunks", directoryHint: .isDirectory))
  }

  public func fileURL(for key: ChunkKey) -> URL {
    folder(for: key.noteID).appending(path: "\(key.sequence).m4a", directoryHint: .notDirectory)
  }

  /// The receiver has the Chunk: its audio and metadata may now leave the
  /// Watch. Once a finished Recording has nothing left, its folder goes too;
  /// never while it still holds PCM audio that is not yet a sent Chunk.
  public func acknowledge(_ key: ChunkKey) throws {
    let fileManager = FileManager.default
    for url in [fileURL(for: key), metadataURL(for: key)]
    where fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
      try fileManager.removeItem(at: url)
    }
    if try journal(noteID: key.noteID)?.isFinished == true,
      try unacknowledgedMetadata(noteID: key.noteID).isEmpty,
      try !holdsPCM(noteID: key.noteID)
    {
      try fileManager.removeItem(at: folder(for: key.noteID))
    }
  }

  /// Where the Chunk's audio is written while it is being recorded, before it
  /// is encoded into `fileURL(for:)`.
  func openFileURL(for key: ChunkKey) -> URL {
    folder(for: key.noteID).appending(path: "\(key.sequence).caf", directoryHint: .notDirectory)
  }

  func prepareFile(for key: ChunkKey) throws -> URL {
    try prepareFolder(for: key.noteID)
    return fileURL(for: key)
  }

  func prepareOpenFile(for key: ChunkKey) throws -> URL {
    try prepareFolder(for: key.noteID)
    return openFileURL(for: key)
  }

  private func prepareFolder(for noteID: UUID) throws {
    try FileManager.default.createDirectory(
      at: folder(for: noteID), withIntermediateDirectories: true)
  }

  /// Removes everything a Recording left on the Watch, for a Recording that
  /// never began.
  func discard(noteID: UUID) throws {
    let folder = folder(for: noteID)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    try FileManager.default.removeItem(at: folder)
  }

  /// Saves a closed Chunk's metadata and moves its Recording's journal on.
  func record(closed metadata: ChunkMetadata, journal: RecordingJournal) throws {
    try JSONEncoder().encode(metadata).write(to: metadataURL(for: metadata.key), options: .atomic)
    try save(journal)
  }

  func save(_ journal: RecordingJournal) throws {
    try prepareFolder(for: journal.recording.noteID)
    try JSONEncoder().encode(journal).write(
      to: journalURL(noteID: journal.recording.noteID), options: .atomic)
  }

  func journal(noteID: UUID) throws -> RecordingJournal? {
    let url = journalURL(noteID: noteID)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
      return nil
    }
    return try JSONDecoder().decode(RecordingJournal.self, from: Data(contentsOf: url))
  }

  /// The journals of every Recording that still has files on the Watch.
  func journals() throws -> [RecordingJournal] {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
      return []
    }
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil
    )
    .compactMap { UUID(uuidString: $0.lastPathComponent) }
    .compactMap { try journal(noteID: $0) }
  }

  /// Chunks that were closed but not yet acknowledged, in Recording and
  /// sequence order. A Chunk whose audio is gone is dropped from the list.
  func unacknowledgedChunks(logger: Logger) throws -> [Chunk] {
    try journals().flatMap { journal in
      try unacknowledgedMetadata(noteID: journal.recording.noteID).compactMap { metadata in
        let file = fileURL(for: metadata.key)
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
          logger.error(
            "Chunk \(metadata.recording.noteID, privacy: .public)/\(metadata.sequence) has no audio left"
          )
          return nil
        }
        return Chunk(metadata: metadata, file: file)
      }
    }
  }

  private func holdsPCM(noteID: UUID) throws -> Bool {
    try FileManager.default.contentsOfDirectory(
      at: folder(for: noteID), includingPropertiesForKeys: nil
    )
    .contains { $0.pathExtension == "caf" }
  }

  private func unacknowledgedMetadata(noteID: UUID) throws -> [ChunkMetadata] {
    let folder = folder(for: noteID)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return []
    }
    let decoder = JSONDecoder()
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" && $0.lastPathComponent != Self.journalName }
      .map { try decoder.decode(ChunkMetadata.self, from: Data(contentsOf: $0)) }
      .sorted { $0.sequence < $1.sequence }
  }

  private static let journalName = "recording.json"

  private func folder(for noteID: UUID) -> URL {
    directory.appending(path: noteID.uuidString, directoryHint: .isDirectory)
  }

  private func metadataURL(for key: ChunkKey) -> URL {
    folder(for: key.noteID).appending(path: "\(key.sequence).json", directoryHint: .notDirectory)
  }

  private func journalURL(noteID: UUID) -> URL {
    folder(for: noteID).appending(path: Self.journalName, directoryHint: .notDirectory)
  }
}

extension ChunkStore: ChunkFiles {}
