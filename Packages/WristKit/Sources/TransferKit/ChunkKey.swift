import Foundation

/// Identifies one Chunk of a Recording. Reassembly is idempotent on this key,
/// so a Chunk delivered twice is stored once.
public struct ChunkKey: Hashable, Codable, Sendable {
  public let noteID: UUID
  public let sequence: Int

  public init(noteID: UUID, sequence: Int) {
    self.noteID = noteID
    self.sequence = sequence
  }
}
