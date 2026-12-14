import Foundation
import NoteKit
import Synchronization
import Testing
import TransferKit

/// The iPhone's messages to the Watch, through the transport seam: an
/// in-memory `UserInfoChannel` that does what WCSession does to a dictionary
/// (it must be a valid property list) and hands it to the Watch's inbox.
@Suite struct WatchMessagesTests {
  struct Received {
    var receipts: [[ChunkKey]] = []
    var summaries: [NoteSummary] = []
    var statuses: [NoteStatusUpdate] = []
    var settings: [DoubleTapSettings] = []
  }

  /// The Watch's side: records what its inbox hands on.
  final class Watch: Sendable {
    private let received = Mutex(Received())
    var seen: Received { received.withLock { $0 } }

    var inbox: WatchInbox {
      WatchInbox(
        receiptsArrived: { keys in self.received.withLock { $0.receipts.append(keys) } },
        summaryArrived: { note in self.received.withLock { $0.summaries.append(note) } },
        statusArrived: { update in self.received.withLock { $0.statuses.append(update) } },
        settingsArrived: { settings in self.received.withLock { $0.settings.append(settings) } }
      )
    }
  }

  /// The transport: checks each dictionary could cross WCSession, then delivers it in order.
  struct Link: UserInfoChannel {
    let inbox: WatchInbox
    func send(_ userInfo: [String: Any]) {
      #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
      inbox.receive(userInfo)
    }
  }

  let watch = Watch()
  let outbox: WatchOutbox

  init() {
    outbox = WatchOutbox(channel: Link(inbox: watch.inbox))
  }

  @Test func theSettingsTheWearerSetOnTheiPhoneArriveOnTheWatch() {
    let settings = DoubleTapSettings(recording: .stop, result: .addToReminders, noteDetail: .off)

    outbox.send(settings)

    #expect(watch.seen.settings == [settings])
  }

  @Test func theLastSettingsSentAreTheLastTheWatchApplies() {
    let first = DoubleTapSettings(recording: .stop, result: .off, noteDetail: .off)
    let last = DoubleTapSettings(recording: .pauseResume, result: .openNote, noteDetail: .nextPage)

    outbox.send(first)
    outbox.send(last)

    #expect(watch.seen.settings == [first, last])
  }

  @Test func aNoteStatusArrivesOnTheWatchWithItsPartialFlag() {
    let update = NoteStatusUpdate(
      noteID: UUID(), recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      status: .failed, isPartial: true)

    outbox.send(update)

    #expect(watch.seen.statuses == [update])
    #expect(watch.seen.settings.isEmpty)
  }

  @Test func eachMessageReachesOnlyItsOwnHandler() {
    let key = ChunkKey(noteID: UUID(), sequence: 2)
    let summary = WatchUserInfoTests.summary

    watch.inbox.receive(ChunkKey.receiptUserInfo(for: [key]))
    watch.inbox.receive(summary.userInfo)
    outbox.send(.standard)

    #expect(watch.seen.receipts == [[key]])
    #expect(watch.seen.summaries == [summary])
    #expect(watch.seen.settings == [.standard])
    #expect(watch.seen.statuses.isEmpty)
  }

  @Test func aDictionaryNobodyRecognisesIsIgnored() {
    watch.inbox.receive(["somethingElse": 1])
    watch.inbox.receive(["doubleTapSettings": Data("not json".utf8)])
    watch.inbox.receive(["noteStatus": "not data"])

    let seen = watch.seen
    #expect(
      seen.receipts.isEmpty && seen.summaries.isEmpty && seen.statuses.isEmpty
        && seen.settings.isEmpty)
  }
}
