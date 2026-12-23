import Foundation
import NoteKit
import Synchronization
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// What comes from the Watch reaches the right command on the iPhone, driven
/// as WCSession drives the link.
@Suite struct PhoneChunkLinkTests {
  enum Command: Equatable {
    case received(ChunkKey)
    case delete(UUID)
    case retry(UUID)
    case deliver(DeliveryRequest)
    case answer(Question)
    case etiquetteAcknowledged
    case reachesWatch(Bool)
  }

  final class Commands: Sendable {
    private let log = Mutex<[Command]>([])
    var all: [Command] { log.withLock { $0 } }
    func add(_ command: Command) { log.withLock { $0.append(command) } }
  }

  final class Receipts: ChunkReceiptChannel {
    private let keys = Mutex<[ChunkKey]>([])
    var sent: [ChunkKey] { keys.withLock { $0 } }
    func send(_ receipts: [ChunkKey]) { keys.withLock { $0 += receipts } }
  }

  let commands = Commands()
  let receipts = Receipts()
  let session = InMemoryWatchSession()
  let outbox: WatchOutbox
  let link: PhoneChunkLink

  init() {
    let commands = commands
    outbox = WatchOutbox(session: session, directory: TestScratch.path("WatchOutbox"))
    link = PhoneChunkLink(
      receiver: ChunkReceiver(
        inbox: ChunkInbox(directory: TestScratch.path("Inbox")), receipts: receipts),
      outbox: outbox,
      received: { commands.add(.received($0.metadata.key)) },
      deletionRequested: { commands.add(.delete($0)) },
      retryRequested: { commands.add(.retry($0)) },
      deliveryRequested: { commands.add(.deliver($0)) },
      questionAsked: { commands.add(.answer($0)) },
      etiquetteAcknowledged: { commands.add(.etiquetteAcknowledged) },
      watchReachChanged: { commands.add(.reachesWatch($0)) })
  }

  @Test func eachRequestOfTheWatchReachesItsCommandAndNoOther() {
    let deleted = UUID()
    let retried = UUID()
    let delivery = DeliveryRequest(noteID: UUID(), destination: .reminders)
    let question = Question(noteID: UUID(), text: "When?")

    link.receive(userInfo: WatchNote.deletionUserInfo(noteID: deleted))
    link.receive(userInfo: WatchNote.retryUserInfo(noteID: retried))
    link.receive(userInfo: delivery.userInfo)
    link.receive(userInfo: question.userInfo)
    link.receive(userInfo: EtiquetteAcknowledgement().userInfo)
    link.receive(userInfo: ["somethingElse": 1])

    #expect(
      commands.all == [
        .delete(deleted), .retry(retried), .deliver(delivery), .answer(question),
        .etiquetteAcknowledged,
      ])
  }

  @Test func aChunkIsHandedOnOnceAndReceiptedEachTime() throws {
    let metadata = ChunkMetadata(
      recording: RecordingStart(noteID: UUID(), mode: .memo), sequence: 0, startMilliseconds: 0,
      durationMilliseconds: 1_000, isFinal: true)
    for _ in 0..<2 {
      let file = TestScratch.path("0.m4a")
      try Data("audio".utf8).write(to: file)
      link.receive(file: file, metadata: metadata.transferMetadata)
    }

    #expect(commands.all == [.received(metadata.key)])
    #expect(receipts.sent == [metadata.key, metadata.key])
  }

  @Test func activationSendsWhatWaitedAndSaysTheWatchCanBeReached() {
    let noteID = UUID()
    session.reach = .notActivated
    outbox.sendDeletion(of: noteID)
    link.watchStateChanged()
    #expect(commands.all == [.reachesWatch(false)])

    session.reach = .watchApp
    link.sessionActivated()

    #expect(session.queued.compactMap(WatchNote.deletion(in:)) == [noteID])
    #expect(commands.all == [.reachesWatch(false), .reachesWatch(true)])
  }

  @Test func saysWhetherAWatchAppIsReachedAsItIsInstalledAndRemoved() {
    session.reach = .noWatchApp
    link.sessionActivated()
    #expect(commands.all == [.reachesWatch(false)])

    session.reach = .watchApp
    link.watchStateChanged()
    session.reach = .noWatchApp
    link.watchStateChanged()

    #expect(commands.all == [.reachesWatch(false), .reachesWatch(true), .reachesWatch(false)])
  }

  @Test func aClipIsRemovedOnceItsTransferEndsButAnotherFileIsNot() throws {
    let clip = TestScratch.path("clip.m4a")
    let other = TestScratch.path("other.m4a")
    try Data("audio".utf8).write(to: clip)
    try Data("audio".utf8).write(to: other)

    link.transferFinished(
      file: clip, metadata: EvidenceClipKey(noteID: UUID(), item: 0).transferMetadata,
      error: CocoaError(.fileReadUnknown))
    link.transferFinished(file: other, metadata: nil, error: nil)

    #expect(!FileManager.default.fileExists(atPath: clip.path(percentEncoded: false)))
    #expect(FileManager.default.fileExists(atPath: other.path(percentEncoded: false)))
  }
}
