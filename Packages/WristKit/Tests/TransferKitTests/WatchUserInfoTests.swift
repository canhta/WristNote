import Foundation
import NoteKit
import Testing
import TransferKit

/// What travels between the iPhone and the Watch by `transferUserInfo`
/// besides Chunk receipts: Note summaries to the Watch, deletions back.
@Suite struct WatchUserInfoTests {
  static let summary = NoteSummary(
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
    ]
  )

  @Test func aNoteSummarySurvivesTheUserInfoDictionary() throws {
    let userInfo = Self.summary.userInfo

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(NoteSummary.summary(in: userInfo) == Self.summary)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
  }

  @Test func receiptsCarryNoNoteSummary() {
    let receipts = ChunkKey.receiptUserInfo(for: [ChunkKey(noteID: UUID(), sequence: 0)])

    #expect(NoteSummary.summary(in: receipts) == nil)
    #expect(NoteSummary.deletion(in: receipts) == nil)
    #expect(NoteSummary.retry(in: receipts) == nil)
  }

  @Test func aRetryRequestSurvivesTheUserInfoDictionaryAndIsNotADeletion() {
    let noteID = UUID()
    let userInfo = NoteSummary.retryUserInfo(noteID: noteID)

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(NoteSummary.retry(in: userInfo) == noteID)
    #expect(NoteSummary.deletion(in: userInfo) == nil)
    #expect(NoteSummary.summary(in: userInfo) == nil)
  }

  @Test func aStatusWithoutItemsSurvivesTheUserInfoDictionary() {
    let status = NoteSummary(
      noteID: UUID(), recordedAt: Date(timeIntervalSince1970: 1_797_213_600), title: "",
      oneLiner: "", mode: .memo, items: [], status: .failed)

    #expect(NoteSummary.summary(in: status.userInfo) == status)
  }

  @Test func aDeletionSurvivesTheUserInfoDictionary() {
    let noteID = UUID()
    let userInfo = NoteSummary.deletionUserInfo(noteID: noteID)

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(NoteSummary.deletion(in: userInfo) == noteID)
    #expect(NoteSummary.summary(in: userInfo) == nil)
  }

  @Test func aDeliveryRequestSurvivesTheUserInfoDictionary() {
    let noteID = UUID()
    let userInfo = DeliveryRequest(noteID: noteID, destination: "reminders").userInfo

    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(
      DeliveryRequest(in: userInfo) == DeliveryRequest(noteID: noteID, destination: "reminders"))
    #expect(NoteSummary.summary(in: userInfo) == nil)
    #expect(NoteSummary.deletion(in: userInfo) == nil)
    #expect(ChunkKey.receipts(in: userInfo).isEmpty)
  }

  @Test func otherMessagesAreNotDeliveryRequests() {
    #expect(DeliveryRequest(in: NoteSummary.deletionUserInfo(noteID: UUID())) == nil)
    #expect(DeliveryRequest(in: Self.summary.userInfo) == nil)
    #expect(DeliveryRequest(in: ["deliverNote": "not a request"]) == nil)
  }
}
