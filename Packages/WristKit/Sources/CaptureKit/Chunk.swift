import Foundation
import NoteKit

/// One fixed-length slice of a Recording's audio, written to its own file on
/// the Watch and handed to a `ChunkTransport` with this metadata.
public struct Chunk: Hashable, Codable, Sendable {
  /// The Note the Recording becomes; shared by every Chunk of one Recording.
  public let noteID: UUID
  /// Position in the Recording, counting from 0 with no holes.
  public let sequence: Int
  /// Where this Chunk starts, measured from the start of the Recording.
  public let startMilliseconds: Int
  public let durationMilliseconds: Int
  /// True only on the last Chunk of the Recording.
  public let isFinal: Bool
  public let mode: Mode
  public let fileURL: URL

  public init(
    noteID: UUID,
    sequence: Int,
    startMilliseconds: Int,
    durationMilliseconds: Int,
    isFinal: Bool,
    mode: Mode,
    fileURL: URL
  ) {
    self.noteID = noteID
    self.sequence = sequence
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
    self.isFinal = isFinal
    self.mode = mode
    self.fileURL = fileURL
  }
}
