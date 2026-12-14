import Foundation
import NoteKit
import Synchronization
import Testing

@testable import TransferKit

/// Stands in for WCSession's user-info queue: tells the outbox whether it is
/// activated, and remembers what was handed to it (as property lists, the
/// form the real queue carries).
final class InMemoryUserInfoSession: UserInfoSession {
  private let state = Mutex<(activated: Bool, sent: [Data])>((false, []))

  var isActivated: Bool {
    get { state.withLock { $0.activated } }
    set { state.withLock { $0.activated = newValue } }
  }

  var sent: [[String: Any]] {
    state.withLock { $0.sent }.compactMap {
      try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
    }
  }

  func transferUserInfo(_ userInfo: [String: Any]) {
    let data = try? PropertyListSerialization.data(
      fromPropertyList: userInfo, format: .binary, options: 0)
    state.withLock { $0.sent.append(data ?? Data()) }
  }
}

@Suite struct UserInfoOutboxTests {
  let suiteName = "UserInfoOutboxTests-\(UUID())"
  let session = InMemoryUserInfoSession()

  func outbox() -> UserInfoOutbox {
    UserInfoOutbox(session: session, suiteName: suiteName, key: "pending")
  }

  @Test func anActiveSessionSendsAtOnce() {
    session.isActivated = true
    let noteID = UUID()

    outbox().send(WatchNote.deletionUserInfo(noteID: noteID))

    #expect(session.sent.count == 1)
    #expect(session.sent.first.flatMap(WatchNote.deletion(in:)) == noteID)
  }

  @Test func requestsMadeWhileTheSessionIsInactiveGoInOrderOnceItActivates() {
    let deleted = UUID()
    let retried = UUID()
    let delivered = UUID()
    let outbox = outbox()

    outbox.send(WatchNote.deletionUserInfo(noteID: deleted))
    outbox.send(WatchNote.retryUserInfo(noteID: retried))
    outbox.send(DeliveryRequest(noteID: delivered, destination: .reminders).userInfo)
    #expect(session.sent.isEmpty)

    session.isActivated = true
    outbox.sessionActivated()

    #expect(session.sent.count == 3)
    #expect(WatchNote.deletion(in: session.sent[0]) == deleted)
    #expect(WatchNote.retry(in: session.sent[1]) == retried)
    #expect(
      DeliveryRequest(in: session.sent[2])
        == DeliveryRequest(noteID: delivered, destination: .reminders))
  }

  @Test func waitingRequestsSurviveARelaunchAndAreSentOnce() {
    let noteID = UUID()
    outbox().send(WatchNote.deletionUserInfo(noteID: noteID))

    // The app quits before the session activates; the next launch activates it.
    let relaunched = outbox()
    session.isActivated = true
    relaunched.sessionActivated()
    relaunched.sessionActivated()

    #expect(session.sent.count == 1)
    #expect(session.sent.first.flatMap(WatchNote.deletion(in:)) == noteID)
  }

  @Test func activationWithNothingWaitingSendsNothing() {
    session.isActivated = true
    outbox().sessionActivated()
    #expect(session.sent.isEmpty)
  }
}
