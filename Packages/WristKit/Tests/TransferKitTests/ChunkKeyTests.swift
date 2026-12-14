import Foundation
import Testing

@testable import TransferKit

@Suite struct ChunkKeyTests {
  @Test func aDuplicateChunkHasTheSameKey() {
    let noteID = UUID()
    let keys: Set = [
      ChunkKey(noteID: noteID, sequence: 0),
      ChunkKey(noteID: noteID, sequence: 0),
      ChunkKey(noteID: noteID, sequence: 1),
      ChunkKey(noteID: UUID(), sequence: 0),
    ]
    #expect(keys.count == 3)
  }
}
