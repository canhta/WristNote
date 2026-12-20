import Foundation
import NoteKit
import Synchronization
import Testing

@testable import TransferKit

/// Stands in for WCSession's user-info queue while the Watch is out of
/// range: everything sent waits there (as property lists, the form the real
/// queue carries), and can be cancelled until it is delivered.
final class InMemoryWatchNoteSession: WatchNoteSession {
  private let waiting = Mutex<[Data]>([])

  var queued: [[String: Any]] { waiting.withLock { $0 }.compactMap(Self.userInfo) }
  var statuses: [NoteStatus] { queued.compactMap { WatchNote(userInfo: $0)?.status } }

  func transferUserInfo(_ userInfo: [String: Any]) {
    let data = try? PropertyListSerialization.data(
      fromPropertyList: userInfo, format: .binary, options: 0)
    waiting.withLock { $0.append(data ?? Data()) }
  }

  func cancelOutstanding(where isSuperseded: ([String: Any]) -> Bool) {
    let keep = waiting.withLock { $0 }.filter { data in
      Self.userInfo(data).map { !isSuperseded($0) } ?? true
    }
    waiting.withLock { $0 = keep }
  }

  /// The Watch came back in range: everything queued is delivered, in order.
  func deliverAll() -> [[String: Any]] {
    let delivered = queued
    waiting.withLock { $0 = [] }
    return delivered
  }

  private static func userInfo(_ data: Data) -> [String: Any]? {
    try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
  }
}

@Suite struct WatchNoteQueueTests {
  let session = InMemoryWatchNoteSession()
  var queue: WatchNoteQueue { WatchNoteQueue(session: session) }

  static func note(_ noteID: UUID, _ status: NoteStatus) -> WatchNote {
    WatchNote(
      noteID: noteID, recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      title: status == .ready ? "Deck for Lan" : "", oneLiner: "", mode: .memo, items: [],
      status: status)
  }

  @Test func aStatusReplacesTheOnesStillWaitingForTheSameNote() {
    let noteID = UUID()

    queue.send(Self.note(noteID, .processing))
    queue.send(Self.note(noteID, .queued))
    queue.send(Self.note(noteID, .processing))
    queue.send(Self.note(noteID, .failed))

    #expect(session.statuses == [.failed])
  }

  @Test func theWatchHearsOnlyTheLatestStatusAfterAnAbsence() {
    let noteID = UUID()
    queue.send(Self.note(noteID, .processing))
    queue.send(Self.note(noteID, .queued))

    let delivered = session.deliverAll().compactMap { WatchNote(userInfo: $0) }

    #expect(delivered.map(\.status) == [.queued])
    #expect(delivered.first?.noteID == noteID)
  }

  @Test func theStatusesOfOtherNotesStay() {
    let first = UUID()
    let second = UUID()

    queue.send(Self.note(first, .processing))
    queue.send(Self.note(second, .processing))
    queue.send(Self.note(first, .queued))

    let waiting = session.queued.compactMap { WatchNote(userInfo: $0) }
    #expect(waiting.map(\.noteID) == [second, first])
    #expect(waiting.map(\.status) == [.processing, .queued])
  }

  @Test func aReadyNoteReplacesTheStatusesBeforeIt() {
    let noteID = UUID()
    queue.send(Self.note(noteID, .processing))
    queue.send(Self.note(noteID, .queued))

    queue.send(Self.note(noteID, .ready))

    #expect(session.statuses == [.ready])
  }

  @Test func aReadyNoteStaysQueuedWhenAStatusFollowsIt() {
    let noteID = UUID()
    queue.send(Self.note(noteID, .ready))

    queue.send(Self.note(noteID, .processing))

    #expect(session.statuses == [.ready, .processing])
  }

  @Test func otherMessagesInTheQueueStay() {
    let noteID = UUID()
    let receipts = ChunkKey.receiptUserInfo(for: [ChunkKey(noteID: noteID, sequence: 0)])
    session.transferUserInfo(receipts)
    session.transferUserInfo(DoubleTapSettings.standard.userInfo)
    queue.send(Self.note(noteID, .processing))

    queue.send(Self.note(noteID, .queued))

    #expect(session.queued.count == 3)
    #expect(ChunkKey.receipts(in: session.queued[0]).count == 1)
    #expect(DoubleTapSettings(userInfo: session.queued[1]) == .standard)
    #expect(session.statuses == [.queued])
  }

  @Test func aDeliveryResultGoesThroughTheQueueAndReplacesTheOlderOneForTheSameDestination() {
    let noteID = UUID()
    let other = DestinationID("files")
    queue.send(Self.note(noteID, .ready))
    queue.send(DeliveryResult(noteID: noteID, destination: .reminders, outcome: .failed))
    queue.send(DeliveryResult(noteID: noteID, destination: other, outcome: .delivered))

    queue.send(DeliveryResult(noteID: noteID, destination: .reminders, outcome: .nothingToAdd))

    let delivered = session.deliverAll()
    #expect(delivered.compactMap { WatchNote(userInfo: $0)?.status } == [.ready])
    #expect(
      delivered.compactMap { DeliveryResult(userInfo: $0) } == [
        DeliveryResult(noteID: noteID, destination: other, outcome: .delivered),
        DeliveryResult(noteID: noteID, destination: .reminders, outcome: .nothingToAdd),
      ])
  }

  @Test func aDeletionCancelsEverythingStillWaitingAboutThatNote() {
    let deleted = UUID()
    let other = UUID()
    queue.send(Self.note(deleted, .ready))
    queue.send(DeliveryResult(noteID: deleted, destination: .reminders, outcome: .delivered))
    queue.send(Self.note(other, .ready))

    queue.sendDeletion(of: deleted)

    let delivered = session.deliverAll()
    #expect(delivered.compactMap { WatchNote(userInfo: $0)?.noteID } == [other])
    #expect(delivered.compactMap { DeliveryResult(userInfo: $0) }.isEmpty)
    #expect(delivered.compactMap(WatchNote.deletion(in:)) == [deleted])
  }
}
