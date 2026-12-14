import Foundation
import NoteKit
import Testing

@testable import TransferKit

/// Evidence clips going iPhone → Watch: how a clip is labelled in transfer,
/// how the Watch keeps it, and how it learns the audio is gone.
@Suite struct EvidenceClipTests {
  let directory: URL

  init() throws {
    directory = FileManager.default.temporaryDirectory
      .appending(path: "EvidenceClipTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  func receivedFile(_ text: String = "aac") throws -> URL {
    let url = directory.appending(path: "received-\(UUID().uuidString).m4a")
    try Data(text.utf8).write(to: url)
    return url
  }

  @Test func aClipsLabelSurvivesTheTransferDictionary() {
    let key = EvidenceClipKey(noteID: UUID(), item: 3)

    #expect(EvidenceClipKey(transferMetadata: key.transferMetadata) == key)
  }

  @Test func aClipIsNeverMistakenForAChunkNorAChunkForAClip() {
    let clip = EvidenceClipKey(noteID: UUID(), item: 0)
    let chunk = ChunkMetadata(
      noteID: UUID(), sequence: 0, startMilliseconds: 0, durationMilliseconds: 30_000,
      isFinal: true, mode: .meeting)

    #expect(throws: TransferError.missingChunkMetadata) {
      try ChunkMetadata(transferMetadata: clip.transferMetadata)
    }
    #expect(EvidenceClipKey(transferMetadata: chunk.transferMetadata) == nil)
    #expect(EvidenceClipKey(transferMetadata: nil) == nil)
  }

  @Test func theWatchKeepsAReceivedClipUntilItsNoteIsRemoved() throws {
    let store = EvidenceClipStore(directory: directory.appending(path: "Evidence"))
    let noteID = UUID()
    let first = EvidenceClipKey(noteID: noteID, item: 0)
    let second = EvidenceClipKey(noteID: noteID, item: 2)
    let other = EvidenceClipKey(noteID: UUID(), item: 0)
    let received = try receivedFile("first")

    try store.save(moving: received, as: first)
    try store.save(moving: try receivedFile("second"), as: second)
    try store.save(moving: try receivedFile("other"), as: other)

    // The received file is moved out of the way before the system deletes it.
    #expect(!FileManager.default.fileExists(atPath: received.path(percentEncoded: false)))
    let kept = try #require(store.clip(for: first))
    #expect(try String(contentsOf: kept, encoding: .utf8) == "first")
    #expect(store.clip(for: EvidenceClipKey(noteID: noteID, item: 1)) == nil)

    try store.expire(noteID: noteID)

    #expect(store.clip(for: first) == nil)
    #expect(store.clip(for: second) == nil)
    #expect(store.clip(for: other) != nil)
  }

  @Test func aClipSentAgainReplacesTheOldOne() throws {
    let store = EvidenceClipStore(directory: directory.appending(path: "Evidence"))
    let key = EvidenceClipKey(noteID: UUID(), item: 0)

    try store.save(moving: try receivedFile("old"), as: key)
    try store.save(moving: try receivedFile("new"), as: key)

    let kept = try #require(store.clip(for: key))
    #expect(try String(contentsOf: kept, encoding: .utf8) == "new")
  }

  @Test func aClipArrivingAfterItsAudioExpiredIsDiscarded() throws {
    let store = EvidenceClipStore(directory: directory.appending(path: "Evidence"))
    let key = EvidenceClipKey(noteID: UUID(), item: 0)
    let late = try receivedFile()

    // The expiry message overtook the clip's file transfer.
    try store.expire(noteID: key.noteID)
    try store.save(moving: late, as: key)

    #expect(store.clip(for: key) == nil)
    #expect(!FileManager.default.fileExists(atPath: late.path(percentEncoded: false)))
  }

  @Test func expiringANoteWithoutClipsIsFine() throws {
    let store = EvidenceClipStore(directory: directory.appending(path: "Evidence"))
    try store.expire(noteID: UUID())
  }

  @Test func theIPhoneTellsTheWatchWhenANotesAudioIsGone() {
    let noteID = UUID()
    let userInfo = EvidenceClipKey.expiryUserInfo(noteID: noteID)

    #expect(EvidenceClipKey.expiry(in: userInfo) == noteID)
    // Each dictionary holds one kind of message.
    #expect(NoteSummary.deletion(in: userInfo) == nil)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
    #expect(EvidenceClipKey.expiry(in: NoteSummary.deletionUserInfo(noteID: noteID)) == nil)
  }
}
