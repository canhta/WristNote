import Foundation
import NoteKit
import Testing
import TransferKit

@Suite struct TransferMetadataTests {
  @Test func chunkMetadataSurvivesTheTransferDictionary() throws {
    let metadata = ChunkMetadata(
      noteID: UUID(), sequence: 7, startMilliseconds: 210_000, durationMilliseconds: 12_345,
      isFinal: true, mode: .lecture, marks: [1_500, 98_765], isPartial: true,
      noticeGiven: true, startedAt: Date(timeIntervalSince1970: 1_800_000_123.456))

    let dictionary = metadata.transferMetadata
    #expect(PropertyListSerialization.propertyList(dictionary, isValidFor: .binary))
    #expect(try ChunkMetadata(transferMetadata: dictionary) == metadata)
  }

  @Test func aDictionaryWithoutChunkMetadataIsRejected() {
    #expect(throws: TransferError.self) { try ChunkMetadata(transferMetadata: nil) }
    #expect(throws: TransferError.self) {
      try ChunkMetadata(transferMetadata: ["noteID": "not a UUID", "sequence": 0])
    }
  }
}
