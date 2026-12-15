import Foundation
import NoteKit
import Testing
import TransferKit

/// Questions and answers between the Watch and the iPhone.
@Suite struct QuestionTransferTests {
  static let request = Question(noteID: UUID(), text: "What did Minh want by Thursday?")
  static let reply = QuestionReply(
    questionID: request.questionID,
    noteID: request.noteID,
    outcome: .answered(
      Answer(
        text: "Minh wanted the budget numbers.",
        isFromTranscript: true,
        evidence: [
          EvidenceSegment(segmentID: 2, startMilliseconds: 12_000, durationMilliseconds: 6_000)
        ])))

  @Test func aQuestionSurvivesTheUserInfoDictionary() {
    let userInfo = Self.request.userInfo

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(Question(userInfo: userInfo) == Self.request)
    #expect(QuestionReply(userInfo: userInfo) == nil)
    #expect(WatchNote(userInfo: userInfo) == nil)
    #expect(WatchNote.deletion(in: userInfo) == nil)
    #expect(WatchNote.retry(in: userInfo) == nil)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
  }

  @Test func anAnswerSurvivesTheUserInfoDictionary() {
    let userInfo = Self.reply.userInfo

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(QuestionReply(userInfo: userInfo) == Self.reply)
    #expect(Question(userInfo: userInfo) == nil)
    #expect(WatchNote(userInfo: userInfo) == nil)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
  }

  @Test func everyFailureSurvivesTheUserInfoDictionary() {
    for failure in [QuestionFailure.noteNotReady, .noEngine, .offline, .failed] {
      let reply = QuestionReply(
        questionID: UUID(), noteID: UUID(), outcome: .failed(failure))
      #expect(QuestionReply(userInfo: reply.userInfo) == reply)
    }
  }

  @Test func otherUserInfoCarriesNoQuestionOrAnswer() {
    let userInfo = WatchNote.deletionUserInfo(noteID: UUID())

    #expect(Question(userInfo: userInfo) == nil)
    #expect(QuestionReply(userInfo: userInfo) == nil)
  }

  @Test func clipMetadataSurvivesTheFileTransferDictionary() {
    let clip = AnswerClipMetadata(questionID: UUID(), segmentID: 3)

    #expect(PropertyListSerialization.propertyList(clip.transferMetadata, isValidFor: .binary))
    #expect(AnswerClipMetadata(transferMetadata: clip.transferMetadata) == clip)
  }

  @Test func aChunksMetadataIsNotClipMetadata() {
    let chunk = ChunkMetadata(
      recording: RecordingStart(noteID: UUID(), mode: .memo), sequence: 0, startMilliseconds: 0,
      durationMilliseconds: 1, isFinal: true)

    #expect(AnswerClipMetadata(transferMetadata: chunk.transferMetadata) == nil)
    #expect(AnswerClipMetadata(transferMetadata: nil) == nil)
  }

  // MARK: - Clips on the Watch

  func store() -> ClipStore {
    ClipStore(
      directory: FileManager.default.temporaryDirectory
        .appending(path: "EvidenceClips-\(UUID().uuidString)", directoryHint: .isDirectory))
  }

  func received(_ text: String = "clip") throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
    try Data(text.utf8).write(to: file)
    return file
  }

  @Test func aStoredClipIsFoundByItsQuestionAndSegmentAndTheReceivedFileIsMoved() throws {
    let store = store()
    let questionID = UUID()
    let file = try received("seg-3")

    try store.save(moving: file, as: AnswerClipMetadata(questionID: questionID, segmentID: 3))

    let clip = try #require(
      store.clip(for: AnswerClipMetadata(questionID: questionID, segmentID: 3)))
    #expect(try String(contentsOf: clip, encoding: .utf8) == "seg-3")
    #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    #expect(store.clip(for: AnswerClipMetadata(questionID: questionID, segmentID: 4)) == nil)
    #expect(store.clip(for: AnswerClipMetadata(questionID: UUID(), segmentID: 3)) == nil)
  }

  @Test func aClipArrivingTwiceReplacesTheFirst() throws {
    let store = store()
    let clip = AnswerClipMetadata(questionID: UUID(), segmentID: 0)

    try store.save(moving: try received("first"), as: clip)
    try store.save(moving: try received("second"), as: clip)

    let file = try #require(
      store.clip(for: AnswerClipMetadata(questionID: clip.questionID, segmentID: 0)))
    #expect(try String(contentsOf: file, encoding: .utf8) == "second")
  }

  @Test func removingAllClipsLeavesNoneAndIsSafeOnAnEmptyStore() throws {
    let store = store()
    try store.removeAll()
    let clip = AnswerClipMetadata(questionID: UUID(), segmentID: 0)
    try store.save(moving: try received(), as: clip)

    try store.removeAll()

    #expect(store.clip(for: AnswerClipMetadata(questionID: clip.questionID, segmentID: 0)) == nil)
  }
}
