import Foundation
import NoteKit
import Synchronization
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// The iPhone's messages to the Watch, through the transport seam: an
/// in-memory session that does what WCSession does to a dictionary (it must be
/// a valid property list) and hands it to the Watch's inbox.
@Suite struct WatchMessagesTests {
  struct Received {
    var receipts: [[ChunkKey]] = []
    var summaries: [WatchNote] = []
    var deletions: [UUID] = []
    var settings: [DoubleTapSettings] = []
    var replies: [QuestionReply] = []
    var expiries: [UUID] = []
    var prompts: [RecordPrompt] = []
    var deliveries: [DeliveryResult] = []
    var templateNames: [WatchTemplateNames] = []
    var etiquetteAcknowledgements = 0
  }

  /// The Watch's side: records what its inbox hands on.
  final class Watch: Sendable {
    private let received = Mutex(Received())
    var seen: Received { received.withLock { $0 } }

    var inbox: WatchInbox {
      WatchInbox(
        receiptsArrived: { keys in self.received.withLock { $0.receipts.append(keys) } },
        noteArrived: { note in self.received.withLock { $0.summaries.append(note) } },
        noteDeleted: { noteID in self.received.withLock { $0.deletions.append(noteID) } },
        settingsArrived: { settings in self.received.withLock { $0.settings.append(settings) } },
        replyArrived: { reply in self.received.withLock { $0.replies.append(reply) } },
        evidenceExpired: { noteID in self.received.withLock { $0.expiries.append(noteID) } },
        promptArrived: { prompt in self.received.withLock { $0.prompts.append(prompt) } },
        deliveryArrived: { result in self.received.withLock { $0.deliveries.append(result) } },
        templateNamesArrived: { names in self.received.withLock { $0.templateNames.append(names) }
        },
        etiquetteAcknowledged: { self.received.withLock { $0.etiquetteAcknowledgements += 1 } }
      )
    }
  }

  /// The iPhone's outbox over a session that reaches `watch` at once.
  static func outbox(to watch: Watch) -> (WatchOutbox, InMemoryWatchSession) {
    let session = InMemoryWatchSession(deliveringTo: watch.inbox)
    return (WatchOutbox(session: session, directory: TestScratch.path("WatchOutbox")), session)
  }

  let watch = Watch()
  let session: InMemoryWatchSession
  let outbox: WatchOutbox

  init() {
    (outbox, session) = Self.outbox(to: watch)
  }

  @Test func theWatchHearsTheEtiquetteAcknowledgementOnlyOnceTheWearerGaveIt() throws {
    let defaults = try #require(UserDefaults(suiteName: "WatchMessagesTests-\(UUID())"))

    outbox.sendEtiquetteAcknowledgement(from: defaults)
    #expect(watch.seen.etiquetteAcknowledgements == 0)

    RecordingNotice.acknowledgeEtiquette(in: defaults)
    outbox.sendEtiquetteAcknowledgement(from: defaults)

    #expect(watch.seen.etiquetteAcknowledgements == 1)
    #expect(watch.seen.settings.isEmpty)
    #expect(watch.seen.prompts.isEmpty)
  }

  /// The session reaching a Watch app again, as it does on every launch,
  /// queues nothing more once the acknowledgement is on its way.
  @Test func theEtiquetteAcknowledgementIsQueuedOnce() throws {
    let defaults = try #require(UserDefaults(suiteName: "WatchMessagesTests-\(UUID())"))
    RecordingNotice.acknowledgeEtiquette(in: defaults)

    outbox.sendEtiquetteAcknowledgement(from: defaults)
    outbox.sendEtiquetteAcknowledgement(from: defaults)
    outbox.sendEtiquetteAcknowledgement(from: defaults)

    #expect(watch.seen.etiquetteAcknowledgements == 1)
  }

  /// Without a Watch app to take it, the acknowledgement goes once one can.
  @Test func theEtiquetteAcknowledgementWaitsForAWatchApp() throws {
    let defaults = try #require(UserDefaults(suiteName: "WatchMessagesTests-\(UUID())"))
    RecordingNotice.acknowledgeEtiquette(in: defaults)
    session.reach = .noWatchApp

    outbox.sendEtiquetteAcknowledgement(from: defaults)
    #expect(watch.seen.etiquetteAcknowledgements == 0)

    session.reach = .watchApp
    outbox.sendEtiquetteAcknowledgement(from: defaults)
    outbox.sendEtiquetteAcknowledgement(from: defaults)

    #expect(watch.seen.etiquetteAcknowledgements == 1)
  }

  /// Got it from the Watch is the iPhone's own, and is not sent back.
  @Test func theEtiquetteAcknowledgementFromTheWatchIsNotSentBack() throws {
    let defaults = try #require(UserDefaults(suiteName: "WatchMessagesTests-\(UUID())"))

    EtiquetteAcknowledgement.receivedFromWatch(in: defaults)
    outbox.sendEtiquetteAcknowledgement(from: defaults)

    #expect(RecordingNotice.isEtiquetteAcknowledged(in: defaults))
    #expect(watch.seen.etiquetteAcknowledgements == 0)
  }

  @Test func theWatchHearsWhenANotesAudioIsGoneAndNothingElse() {
    let noteID = UUID()

    outbox.sendEvidenceExpiry(of: noteID)

    #expect(watch.seen.expiries == [noteID])
    #expect(watch.seen.summaries.isEmpty)
    #expect(watch.seen.settings.isEmpty)
    #expect(watch.seen.receipts.isEmpty)
  }

  @Test func theSettingsTheWearerSetOnTheiPhoneArriveOnTheWatch() {
    let settings = DoubleTapSettings(
      recording: .stop, noteReady: .deliver(.reminders), noteDetail: .off)

    outbox.send(settings)

    #expect(watch.seen.settings == [settings])
  }

  @Test func theLastSettingsSentAreTheLastTheWatchApplies() {
    let first = DoubleTapSettings(recording: .stop, noteReady: .off, noteDetail: .off)
    let last = DoubleTapSettings(
      recording: .pauseResume, noteReady: .deliver(.reminders), noteDetail: .nextPage)

    outbox.send(first)
    outbox.send(last)

    #expect(watch.seen.settings == [first, last])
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
  }

  @Test func anAnswerToAQuestionReachesOnlyTheAnswerHandler() {
    watch.inbox.receive(QuestionTransferTests.reply.userInfo)

    #expect(watch.seen.replies == [QuestionTransferTests.reply])
    #expect(watch.seen.summaries.isEmpty && watch.seen.settings.isEmpty)
    #expect(watch.seen.receipts.isEmpty && watch.seen.expiries.isEmpty)
  }

  @Test func theResultOfADeliveryReachesOnlyTheDeliveryHandler() {
    let result = DeliveryResult(noteID: UUID(), destination: .reminders, outcome: .nothingToAdd)

    outbox.send(result)

    #expect(watch.seen.deliveries == [result])
    #expect(watch.seen.summaries.isEmpty && watch.seen.settings.isEmpty)
    #expect(watch.seen.replies.isEmpty && watch.seen.receipts.isEmpty)
    #expect(DeliveryRequest(in: result.userInfo) == nil)
  }

  @Test func aNoteDeletedOnTheiPhoneReachesOnlyTheDeletionHandler() {
    let noteID = UUID()

    outbox.sendDeletion(of: noteID)

    #expect(watch.seen.deletions == [noteID])
    #expect(watch.seen.summaries.isEmpty && watch.seen.expiries.isEmpty)
  }

  @Test func aDictionaryNobodyRecognisesIsIgnored() {
    watch.inbox.receive(["somethingElse": 1])
    watch.inbox.receive(["doubleTapSettings": Data("not json".utf8)])
    watch.inbox.receive(["deliveryResult": Data("not json".utf8)])

    let seen = watch.seen
    #expect(seen.receipts.isEmpty && seen.summaries.isEmpty && seen.settings.isEmpty)
    #expect(seen.deliveries.isEmpty)
  }
}

@Suite struct RecordPromptTests {
  @Test func aPromptSentFromTheiPhoneReachesTheWatchWithItsEventAndMode() {
    let prompt = RecordPrompt(eventTitle: "Design sync", mode: .meeting)
    let watch = WatchMessagesTests.Watch()
    let (outbox, _) = WatchMessagesTests.outbox(to: watch)

    #expect(outbox.send(prompt))

    #expect(watch.seen.prompts == [prompt])
    #expect(watch.seen.settings.isEmpty && watch.seen.summaries.isEmpty)
  }

  @Test func aMalformedPromptIsIgnored() {
    let watch = WatchMessagesTests.Watch()

    watch.inbox.receive(["recordPrompt": Data("not json".utf8)])

    #expect(watch.seen.prompts.isEmpty)
  }
}

/// The Template names the Watch shows travel as application context: only the
/// latest matters, so each update replaces the last and the Watch reads the
/// newest when it launches.
@Suite struct WatchTemplateNamesTests {
  static let start = Date(timeIntervalSince1970: 1_800_000_000)
  static let names = WatchTemplateNames(
    modes: [.meeting: "1:1", .lecture: "Lecture / Class"],
    nextEvent: .init(
      start: start, end: start.addingTimeInterval(1_800), templateName: "Stand-up"))

  @Test func theLatestNamesReachTheWatchOnLaunchAndNothingElseDoes() {
    let watch = WatchMessagesTests.Watch()
    let (outbox, session) = WatchMessagesTests.outbox(to: watch)
    let stale = WatchTemplateNames(modes: [.meeting: "Interview"])

    outbox.send(stale)
    outbox.send(Self.names)
    watch.inbox.receive(applicationContext: session.applicationContext)

    #expect(watch.seen.templateNames == [Self.names])
    #expect(watch.seen.summaries.isEmpty && watch.seen.settings.isEmpty)
    #expect(watch.seen.prompts.isEmpty && watch.seen.deliveries.isEmpty)
  }

  @Test func theWatchShowsTheEventsNameAroundTheEventAndTheModesNameOtherwise() {
    let names = Self.names
    let during = Self.start.addingTimeInterval(600)

    #expect(names.name(for: .meeting, at: during) == "Stand-up")
    #expect(
      names.name(for: .memo, at: Self.start.addingTimeInterval(-600)) == "Stand-up",
      "just before it starts")
    #expect(names.name(for: .meeting, at: Self.start.addingTimeInterval(-3_600)) == "1:1")
    #expect(
      names.name(for: .lecture, at: Self.start.addingTimeInterval(3_600)) == "Lecture / Class")
    #expect(
      names.name(for: .auto, at: Self.start.addingTimeInterval(3_600)) == nil,
      "an auto Recording is a memo until the Note is written, and memos use Default")
    #expect(WatchTemplateNames(modes: [:]).name(for: .meeting, at: during) == nil)
    let plainEvent = WatchTemplateNames(
      modes: [.meeting: "1:1"],
      nextEvent: .init(start: Self.start, end: Self.start.addingTimeInterval(1_800)))
    #expect(
      plainEvent.name(for: .meeting, at: during) == nil,
      "an event written with Default shows no name, not the Mode's")
  }

  @Test func aContextNobodyRecognisesOrAMalformedOneIsIgnored() {
    let watch = WatchMessagesTests.Watch()

    watch.inbox.receive(applicationContext: [:])
    watch.inbox.receive(applicationContext: ["watchTemplateNames": Data("not json".utf8)])
    watch.inbox.receive(Self.names.userInfo)

    #expect(watch.seen.templateNames.isEmpty, "a user-info queue message is not a context")
  }
}
