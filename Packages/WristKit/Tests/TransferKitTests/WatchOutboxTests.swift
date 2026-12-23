import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// Everything the iPhone sends the Watch, through the session seam: what the
/// Watch hears after it was out of range, and after the session was not
/// active.
@Suite struct WatchOutboxTests {
  let session = InMemoryWatchSession()
  let directory = TestScratch.path("WatchOutbox")
  /// A new one each time, as after a relaunch: what waits is on disk.
  var outbox: WatchOutbox { WatchOutbox(session: session, directory: directory) }
  var statuses: [NoteStatus] { session.queued.compactMap { WatchNote(userInfo: $0)?.status } }

  static func note(_ noteID: UUID, _ status: NoteStatus) -> WatchNote {
    WatchNote(
      noteID: noteID, recordedAt: Date(timeIntervalSince1970: 1_797_213_600),
      title: status == .ready ? "Deck for Lan" : "", oneLiner: "", mode: .memo, items: [],
      status: status)
  }

  @Test func aStatusReplacesTheOnesStillWaitingForTheSameNote() {
    let noteID = UUID()

    outbox.send(Self.note(noteID, .processing))
    outbox.send(Self.note(noteID, .queued))
    outbox.send(Self.note(noteID, .processing))
    outbox.send(Self.note(noteID, .failed))

    #expect(statuses == [.failed])
  }

  @Test func theWatchHearsOnlyTheLatestStatusAfterAnAbsence() {
    let noteID = UUID()
    outbox.send(Self.note(noteID, .processing))
    outbox.send(Self.note(noteID, .queued))

    let delivered = session.deliverAll().compactMap { WatchNote(userInfo: $0) }

    #expect(delivered.map(\.status) == [.queued])
    #expect(delivered.first?.noteID == noteID)
  }

  @Test func theStatusesOfOtherNotesStay() {
    let first = UUID()
    let second = UUID()

    outbox.send(Self.note(first, .processing))
    outbox.send(Self.note(second, .processing))
    outbox.send(Self.note(first, .queued))

    let waiting = session.queued.compactMap { WatchNote(userInfo: $0) }
    #expect(waiting.map(\.noteID) == [second, first])
    #expect(waiting.map(\.status) == [.processing, .queued])
  }

  @Test func aReadyNoteReplacesTheStatusesBeforeIt() {
    let noteID = UUID()
    outbox.send(Self.note(noteID, .processing))
    outbox.send(Self.note(noteID, .queued))

    outbox.send(Self.note(noteID, .ready))

    #expect(statuses == [.ready])
  }

  @Test func aReadyNoteStaysQueuedWhenAStatusFollowsIt() {
    let noteID = UUID()
    outbox.send(Self.note(noteID, .ready))

    outbox.send(Self.note(noteID, .processing))

    #expect(statuses == [.ready, .processing])
  }

  @Test func otherMessagesInTheQueueStay() {
    let noteID = UUID()
    let receipts = ChunkKey.receiptUserInfo(for: [ChunkKey(noteID: noteID, sequence: 0)])
    session.transferUserInfo(receipts)
    session.transferUserInfo(DoubleTapSettings.standard.userInfo)
    outbox.send(Self.note(noteID, .processing))

    outbox.send(Self.note(noteID, .queued))

    #expect(session.queued.count == 3)
    #expect(ChunkKey.receipts(in: session.queued[0]).count == 1)
    #expect(DoubleTapSettings(userInfo: session.queued[1]) == .standard)
    #expect(statuses == [.queued])
  }

  @Test func aDeliveryResultGoesThroughTheQueueAndReplacesTheOlderOneForTheSameDestination() {
    let noteID = UUID()
    let other = DestinationID("files")
    outbox.send(Self.note(noteID, .ready))
    outbox.send(DeliveryResult(noteID: noteID, destination: .reminders, outcome: .failed))
    outbox.send(DeliveryResult(noteID: noteID, destination: other, outcome: .delivered))

    outbox.send(DeliveryResult(noteID: noteID, destination: .reminders, outcome: .nothingToAdd))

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
    outbox.send(Self.note(deleted, .ready))
    outbox.send(DeliveryResult(noteID: deleted, destination: .reminders, outcome: .delivered))
    outbox.send(Self.note(other, .ready))

    outbox.sendDeletion(of: deleted)

    let delivered = session.deliverAll()
    #expect(delivered.compactMap { WatchNote(userInfo: $0)?.noteID } == [other])
    #expect(delivered.compactMap { DeliveryResult(userInfo: $0) }.isEmpty)
    #expect(delivered.compactMap(WatchNote.deletion(in:)) == [deleted])
  }

  // MARK: - Before the session activates

  @Test func whatIsSentBeforeActivationGoesAfterItInOrder() {
    let deleted = UUID()
    let expired = UUID()
    let ready = Self.note(UUID(), .ready)
    let result = DeliveryResult(noteID: UUID(), destination: .reminders, outcome: .delivered)
    session.reach = .notActivated

    outbox.sendDeletion(of: deleted)
    outbox.sendEvidenceExpiry(of: expired)
    #expect(outbox.send(ready))
    outbox.send(result)
    #expect(session.queued.isEmpty)

    session.reach = .watchApp
    outbox.sessionActivated()
    outbox.sessionActivated()

    let sent = session.queued
    #expect(sent.count == 4)
    #expect(sent.first.flatMap(WatchNote.deletion(in:)) == deleted)
    #expect(sent.compactMap(EvidenceClipKey.expiry(in:)) == [expired])
    #expect(sent.compactMap { WatchNote(userInfo: $0) } == [ready])
    #expect(sent.last.flatMap(DeliveryResult.init(userInfo:)) == result)
  }

  @Test func aWaitingStatusIsSupersededAndADeletionLeavesNothingElseOfItsNote() {
    let noteID = UUID()
    let deleted = UUID()
    session.reach = .notActivated

    outbox.send(Self.note(noteID, .queued))
    outbox.send(Self.note(deleted, .ready))
    outbox.send(Self.note(noteID, .processing))
    outbox.sendDeletion(of: deleted)
    session.reach = .watchApp
    outbox.sessionActivated()

    #expect(statuses == [.processing])
    #expect(session.queued.compactMap(WatchNote.deletion(in:)) == [deleted])
  }

  /// A status still in the session's queue from before it went inactive is
  /// taken back by the one that waited here.
  @Test func aStatusThatWaitedSupersedesOneTheSessionStillHolds() {
    let noteID = UUID()
    outbox.send(Self.note(noteID, .queued))
    session.reach = .notActivated
    outbox.send(Self.note(noteID, .failed))

    session.reach = .watchApp
    outbox.sessionActivated()

    #expect(statuses == [.failed])
  }

  @Test func whatWaitsIsDroppedWhenThereTurnsOutToBeNoWatchApp() {
    session.reach = .notActivated
    outbox.send(Self.note(UUID(), .ready))
    session.reach = .noWatchApp
    outbox.sessionActivated()

    #expect(!FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)))
    session.reach = .watchApp
    outbox.sessionActivated()
    #expect(session.queued.isEmpty)
  }

  /// The session is active before the outbox hears of it: what is sent in
  /// between must not overtake what waits, or a deleted Note comes back.
  @Test(arguments: [[], [UUID()]])
  func whatWaitsGoesBeforeAMessageSentAsTheSessionActivates(others: [UUID]) {
    let deleted = UUID()
    session.reach = .notActivated
    outbox.send(Self.note(deleted, .ready))
    for other in others { outbox.send(Self.note(other, .ready)) }

    session.reach = .watchApp
    outbox.sendDeletion(of: deleted)
    outbox.sessionActivated()

    #expect(session.queued.compactMap { WatchNote(userInfo: $0)?.noteID } == others)
    #expect(session.queued.last.flatMap(WatchNote.deletion(in:)) == deleted)
    #expect(session.queued.count == others.count + 1)
  }

  // MARK: - Clips

  func clip() throws -> URL {
    let file = TestScratch.path("clip.m4a")
    try Data("audio".utf8).write(to: file)
    return file
  }

  func exists(_ file: URL) -> Bool {
    FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
  }

  @Test func anAnswerAndItsClipSentBeforeActivationGoAfterIt() throws {
    let clip = try clip()
    session.reach = .notActivated

    #expect(outbox.send(QuestionTransferTests.reply, clips: [2: clip]))
    // The system may empty the temporary folder before the session activates.
    #expect(!exists(clip))
    session.reach = .watchApp
    outbox.sessionActivated()

    #expect(
      session.queued.compactMap { QuestionReply(userInfo: $0) } == [QuestionTransferTests.reply])
    let file = try #require(session.files.first)
    #expect(session.files.count == 1)
    #expect(try Data(contentsOf: file.url) == Data("audio".utf8))
    #expect(
      AnswerClipMetadata(transferMetadata: file.metadata)
        == AnswerClipMetadata(questionID: QuestionTransferTests.reply.questionID, segmentID: 2))
  }

  @Test func deletingANoteTakesBackItsClipsThatWait() throws {
    let deleted = UUID()
    let other = EvidenceClipKey(noteID: UUID(), item: 0)
    session.reach = .notActivated
    outbox.send(clip: try clip(), as: EvidenceClipKey(noteID: deleted, item: 0))
    outbox.send(clip: try clip(), as: other)

    outbox.sendDeletion(of: deleted)
    session.reach = .watchApp
    outbox.sessionActivated()

    #expect(session.files.compactMap { EvidenceClipKey(transferMetadata: $0.metadata) } == [other])
  }

  @Test func aClipNoWatchAppCanTakeIsRemoved() throws {
    let clip = try clip()
    session.reach = .noWatchApp

    outbox.send(clip: clip, as: EvidenceClipKey(noteID: UUID(), item: 0))

    #expect(!exists(clip))
    #expect(session.files.isEmpty)
  }

  // MARK: - Record prompts

  @Test(arguments: [WatchReach.noWatchApp, .notActivated])
  func aPromptThatCannotGoNowIsNotSentAndNeverComesLate(reach: WatchReach) {
    session.reach = reach

    #expect(!outbox.send(RecordPrompt(eventTitle: "Design sync", mode: .meeting)))

    session.reach = .watchApp
    outbox.sessionActivated()
    #expect(session.queued.isEmpty)
  }
}
