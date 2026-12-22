import Foundation
import NoteKit

/// What is settled when a Recording starts. Every Chunk of the Recording
/// carries the same, and the Watch keeps it in the Recording's journal.
public struct RecordingStart: Codable, Hashable, Sendable {
  /// The ID of the Note the Recording becomes.
  public let noteID: UUID
  public let mode: Mode
  /// The Recording played its start sound before capture began.
  public let noticeGiven: Bool
  /// The wall-clock time the Recording started; for an imported file, when
  /// the file was made, when that is known.
  public let startedAt: Date
  /// Where the audio comes from: the Watch, the iPhone or an imported file.
  public let source: RecordingSource
  /// An imported file's name without its extension, which names the Note
  /// until the Note is written; nil for a Recording made on a device.
  public let fileName: String?

  public init(
    noteID: UUID, mode: Mode, noticeGiven: Bool = false, startedAt: Date = .now,
    source: RecordingSource = .watch, fileName: String? = nil
  ) {
    self.noteID = noteID
    self.mode = mode
    self.noticeGiven = noticeGiven
    self.startedAt = startedAt
    self.source = source
    self.fileName = fileName
  }
}

/// What travels with every Chunk of a Recording.
public struct ChunkMetadata: Codable, Hashable, Sendable {
  public let recording: RecordingStart
  public let sequence: Int
  public let startMilliseconds: Int
  public let durationMilliseconds: Int
  /// Set on the last Chunk of a Recording.
  public let isFinal: Bool
  /// The Wearer's Marks that fall in this Chunk, in milliseconds from the
  /// start of the Recording.
  public let marks: [Int]
  /// Set on the final Chunk when the Recording was cut short without the
  /// Wearer stopping it, such as an interruption never resumed.
  public let isPartial: Bool

  public init(
    recording: RecordingStart,
    sequence: Int,
    startMilliseconds: Int,
    durationMilliseconds: Int,
    isFinal: Bool,
    marks: [Int] = [],
    isPartial: Bool = false
  ) {
    self.recording = recording
    self.sequence = sequence
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
    self.isFinal = isFinal
    self.marks = marks
    self.isPartial = isPartial
  }

  public var key: ChunkKey {
    ChunkKey(noteID: recording.noteID, sequence: sequence)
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
