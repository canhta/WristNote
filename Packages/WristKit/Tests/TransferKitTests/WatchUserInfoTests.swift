import Foundation
import NoteKit
import Testing
import TransferKit

/// What travels between the iPhone and the Watch by `transferUserInfo`
/// besides Chunk receipts: Note summaries to the Watch, deletions back.
@Suite struct WatchUserInfoTests {
  static let summary = WatchNote(
    noteID: UUID(),
    recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
    title: "Deck for Lan",
    oneLiner: "Send Lan the revised deck by Friday.",
    mode: .memo,
    isPartial: true,
    items: [
      ItemContent(
        kind: .commitment,
        text: "Send Lan the revised deck by Friday.",
        wristText: "Send Lan the revised deck",
        owner: .me,
        due: Date(timeIntervalSince1970: 1_797_526_800),
        confidence: 0.9,
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0)
      )
    ],
    flaggedMarks: [
      FlaggedMark(
        summary: "Pricing was the open question.",
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 10_000))
    ]
  )

  @Test func aWatchNoteSurvivesTheUserInfoDictionary() throws {
    let userInfo = Self.summary.userInfo

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(WatchNote(userInfo: userInfo) == Self.summary)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
  }

  @Test func receiptsCarryNoWatchNote() {
    let receipts = ChunkKey.receiptUserInfo(for: [ChunkKey(noteID: UUID(), sequence: 0)])

    #expect(WatchNote(userInfo: receipts) == nil)
    #expect(WatchNote.deletion(in: receipts) == nil)
    #expect(WatchNote.retry(in: receipts) == nil)
  }

  @Test func aRetryRequestSurvivesTheUserInfoDictionaryAndIsNotADeletion() {
    let noteID = UUID()
    let userInfo = WatchNote.retryUserInfo(noteID: noteID)

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(WatchNote.retry(in: userInfo) == noteID)
    #expect(WatchNote.deletion(in: userInfo) == nil)
    #expect(WatchNote(userInfo: userInfo) == nil)
  }

  @Test func aStatusWithoutItemsSurvivesTheUserInfoDictionary() {
    let status = WatchNote(
      noteID: UUID(), recordedAt: Date(timeIntervalSince1970: 1_797_213_600), title: "",
      oneLiner: "", mode: .memo, items: [], status: .failed)

    #expect(WatchNote(userInfo: status.userInfo) == status)
  }

  @Test func aDeletionSurvivesTheUserInfoDictionary() {
    let noteID = UUID()
    let userInfo = WatchNote.deletionUserInfo(noteID: noteID)

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(WatchNote.deletion(in: userInfo) == noteID)
    #expect(WatchNote(userInfo: userInfo) == nil)
  }

  @Test func aDeliveryRequestSurvivesTheUserInfoDictionary() {
    let noteID = UUID()
    let userInfo = DeliveryRequest(noteID: noteID, destination: .reminders).userInfo

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(
      DeliveryRequest(in: userInfo) == DeliveryRequest(noteID: noteID, destination: .reminders))
    #expect(WatchNote(userInfo: userInfo) == nil)
    #expect(WatchNote.deletion(in: userInfo) == nil)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
  }

  @Test func otherMessagesAreNotDeliveryRequests() {
    #expect(DeliveryRequest(in: WatchNote.deletionUserInfo(noteID: UUID())) == nil)
    #expect(DeliveryRequest(in: Self.summary.userInfo) == nil)
    #expect(DeliveryRequest(in: ["deliverNote": "not a request"]) == nil)
  }
}
