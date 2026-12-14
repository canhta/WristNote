import Foundation
import NoteKit

/// What travels with every Chunk of a Recording.
public struct ChunkMetadata: Codable, Hashable, Sendable {
  public let noteID: UUID
  public let sequence: Int
  public let startMilliseconds: Int
  public let durationMilliseconds: Int
  /// Set on the last Chunk of a Recording.
  public let isFinal: Bool
  public let mode: Mode
  /// The Wearer's Marks that fall in this Chunk, in milliseconds from the
  /// start of the Recording.
  public let marks: [Int]
  /// Set on the final Chunk when the Recording was cut short without the
  /// Wearer stopping it, such as an interruption never resumed.
  public let isPartial: Bool
  /// The Recording played its start sound before capture began. Every Chunk
  /// of the Recording carries the same value.
  public let noticeGiven: Bool
  /// The wall-clock time the Recording started, the same on every Chunk of it.
  public let startedAt: Date

  public init(
    noteID: UUID,
    sequence: Int,
    startMilliseconds: Int,
    durationMilliseconds: Int,
    isFinal: Bool,
    mode: Mode,
    marks: [Int] = [],
    isPartial: Bool = false,
    noticeGiven: Bool = false,
    startedAt: Date = .now
  ) {
    self.noteID = noteID
    self.sequence = sequence
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
    self.isFinal = isFinal
    self.mode = mode
    self.marks = marks
    self.isPartial = isPartial
    self.noticeGiven = noticeGiven
    self.startedAt = startedAt
  }

  public var key: ChunkKey {
    ChunkKey(noteID: noteID, sequence: sequence)
  }
}

/// A fixed-length slice of a Recording's audio and its metadata.
public struct Chunk: Hashable, Sendable {
  public let metadata: ChunkMetadata
  /// The Chunk's AAC audio file.
  public let file: URL

  public init(metadata: ChunkMetadata, file: URL) {
    self.metadata = metadata
    self.file = file
  }
}
