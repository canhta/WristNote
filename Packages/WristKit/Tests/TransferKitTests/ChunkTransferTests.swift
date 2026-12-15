import CaptureKit
import Foundation
import NoteKit
import Testing
import TransferKit
import WristKitTestSupport

@Suite(.timeLimit(.minutes(1)))
struct ChunkTransferTests {
  let session = InMemorySession()
  let clock = TestClock()
  let root: URL
  let watchStore: ChunkStore
  let phoneInbox: ChunkInbox
  let sender: ChunkSender
  let receipts: ReceiptRelay
  let receiver: ChunkReceiver
  let noteID = UUID()

  init() {
    root = FileManager.default.temporaryDirectory
      .appending(path: "ChunkTransferTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let watchStore = ChunkStore(directory: root.appending(path: "Watch"))
    self.watchStore = watchStore
    phoneInbox = ChunkInbox(directory: root.appending(path: "Phone"))
    sender = ChunkSender(
      session: session, clock: clock, retryDelay: .seconds(5), receiptTimeout: .seconds(60)
    ) { key in
      try watchStore.acknowledge(key)
    }
    receipts = ReceiptRelay(sender: sender)
    receiver = ChunkReceiver(inbox: phoneInbox, receipts: receipts)
  }

  /// A Chunk the Recorder has closed, with its audio on the Watch.
  func recordedChunk(_ sequence: Int, isFinal: Bool = false) throws -> Chunk {
    let metadata = ChunkMetadata(
      recording: RecordingStart(noteID: noteID, mode: .meeting), sequence: sequence,
      startMilliseconds: sequence * 30_000, durationMilliseconds: 30_000, isFinal: isFinal)
    let file = watchStore.fileURL(for: metadata.key)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("audio \(sequence)".utf8).write(to: file)
    return Chunk(metadata: metadata, file: file)
  }

  /// The iPhone receives the transfer's file and sends its receipt; then the
  /// Watch hears the transfer succeeded.
  @discardableResult
  func deliver(_ transfer: Chunk) throws -> Chunk? {
    let received = try receiver.receive(
      file: transfer.file, metadata: transfer.metadata.transferMetadata)
    sender.transferFinished(transfer, error: nil)
    return received
  }

  func isOnWatch(_ chunk: Chunk) -> Bool {
    FileManager.default.fileExists(atPath: chunk.file.path(percentEncoded: false))
  }

  @Test func aDeliveredChunkIsStoredOnTheIPhoneAndLeavesTheWatch() throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0, isFinal: true)

    sender.send(chunk)
    #expect(session.transfers == [chunk])
    let received = try #require(try deliver(chunk))

    #expect(received.metadata == chunk.metadata)
    #expect(try Data(contentsOf: received.file) == Data("audio 0".utf8))
    #expect(try phoneInbox.progress(noteID: noteID)?.isComplete == true)
    #expect(!isOnWatch(chunk))
  }

  @Test func aChunkStaysOnTheWatchUntilItsTransferSucceeds() throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0)

    sender.send(chunk)
    #expect(isOnWatch(chunk))
    sender.transferFinished(chunk, error: InMemorySession.Failure())
    #expect(isOnWatch(chunk))
  }

  @Test func aFailedTransferIsRetriedAndThenAcknowledged() async throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0, isFinal: true)

    sender.send(chunk)
    sender.transferFinished(chunk, error: InMemorySession.Failure())
    clock.advance(by: .seconds(4))
    #expect(session.transfers.count == 1)
    clock.advance(by: .seconds(1))
    await session.waitForTransfers(2)

    #expect(session.transfers == [chunk, chunk])
    #expect(isOnWatch(chunk))
    try deliver(session.transfers[1])
    #expect(!isOnWatch(chunk))
    #expect(try phoneInbox.progress(noteID: noteID)?.isComplete == true)
  }

  @Test func repeatedFailuresWaitLongerEachTime() async throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0)
    sender.send(chunk)

    sender.transferFinished(chunk, error: InMemorySession.Failure())
    clock.advance(by: .seconds(5))
    await session.waitForTransfers(2)
    sender.transferFinished(chunk, error: InMemorySession.Failure())
    clock.advance(by: .seconds(9))
    #expect(session.transfers.count == 2)
    clock.advance(by: .seconds(1))
    await session.waitForTransfers(3)
  }

  @Test func aChunkDeliveredTwiceIsStoredOnce() throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0, isFinal: true)
    sender.send(chunk)

    let first = try deliver(chunk)
    let second = try deliver(chunk)

    #expect(first != nil)
    #expect(second == nil)
    #expect(receipts.sent == [[chunk.metadata.key], [chunk.metadata.key]])
    #expect(try phoneInbox.progress(noteID: noteID)?.receivedSequences == [0])
    #expect(
      sender.progress(noteID: noteID)
        == SyncProgress(noteID: noteID, deliveredChunks: 1, sentChunks: 1, isFinalSent: true))
  }

  @Test func chunksWaitUntilTheSessionIsActivated() throws {
    let first = try recordedChunk(0)
    let second = try recordedChunk(1)
    sender.send(second)
    sender.send(first)
    #expect(session.transfers.isEmpty)

    sender.sessionActivated(outstanding: [])
    #expect(session.transfers == [first, second])
  }

  @Test func failedChunksAreResentAtOnceWhenTheIPhoneIsBackInRange() throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0)
    sender.send(chunk)
    sender.transferFinished(chunk, error: InMemorySession.Failure())

    sender.counterpartBecameReachable()
    #expect(session.transfers == [chunk, chunk])
    clock.advance(by: .seconds(5))
    #expect(session.transfers == [chunk, chunk])
  }

  @Test func progressCountsDeliveredChunksAgainstSentOnes() throws {
    sender.sessionActivated(outstanding: [])
    let chunks = try [recordedChunk(0), recordedChunk(1), recordedChunk(2, isFinal: true)]
    #expect(sender.progress(noteID: noteID) == nil)

    sender.send(chunks[0])
    sender.send(chunks[1])
    try deliver(chunks[0])
    #expect(
      sender.progress(noteID: noteID)
        == SyncProgress(noteID: noteID, deliveredChunks: 1, sentChunks: 2, isFinalSent: false))

    sender.send(chunks[2])
    try deliver(chunks[2])
    try deliver(chunks[1])
    let done = try #require(sender.progress(noteID: noteID))
    #expect(
      done == SyncProgress(noteID: noteID, deliveredChunks: 3, sentChunks: 3, isFinalSent: true))
    #expect(done.isComplete)
  }

  @Test func progressUpdatesArePublished() async throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0, isFinal: true)
    sender.send(chunk)
    try deliver(chunk)

    var updates = sender.progressUpdates.makeAsyncIterator()
    #expect(await updates.next()?.deliveredChunks == 0)
    #expect(await updates.next()?.isComplete == true)
  }

  @Test func transfersStillOutstandingAfterARelaunchAreCountedAndAcknowledged() throws {
    let chunks = try [recordedChunk(0), recordedChunk(1, isFinal: true)]

    sender.sessionActivated(outstanding: chunks)
    #expect(session.transfers.isEmpty)
    #expect(sender.progress(noteID: noteID)?.sentChunks == 2)

    try deliver(chunks[0])
    try deliver(chunks[1])
    #expect(sender.progress(noteID: noteID)?.isComplete == true)
    #expect(chunks.allSatisfy { !isOnWatch($0) })
  }

  @Test func aChunkTheIPhoneFailsToStoreStaysOnTheWatchAndIsResent() async throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0, isFinal: true)
    let blocked = root.appending(path: "Blocked")
    try Data().write(to: blocked)
    let failingReceiver = ChunkReceiver(inbox: ChunkInbox(directory: blocked), receipts: receipts)

    sender.send(chunk)
    #expect(throws: (any Error).self) {
      try failingReceiver.receive(file: chunk.file, metadata: chunk.metadata.transferMetadata)
    }
    sender.transferFinished(chunk, error: nil)
    #expect(receipts.sent.isEmpty)
    #expect(isOnWatch(chunk))
    #expect(sender.progress(noteID: noteID)?.deliveredChunks == 0)

    clock.advance(by: .seconds(60))
    await session.waitForTransfers(2)
    try deliver(session.transfers[1])

    #expect(!isOnWatch(chunk))
    #expect(try phoneInbox.progress(noteID: noteID)?.isComplete == true)
    #expect(sender.progress(noteID: noteID)?.isComplete == true)
  }

  @Test func aTransferReportedSuccessfulDoesNotDeleteTheChunkWithoutAReceipt() throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0)
    sender.send(chunk)

    sender.transferFinished(chunk, error: nil)

    #expect(isOnWatch(chunk))
  }

  @Test func aReceiptBeforeTheTransferFinishesStillAcknowledges() throws {
    sender.sessionActivated(outstanding: [])
    let chunk = try recordedChunk(0)
    sender.send(chunk)

    sender.receiptsArrived([chunk.metadata.key])

    #expect(!isOnWatch(chunk))
    #expect(sender.progress(noteID: noteID)?.deliveredChunks == 1)
  }

  @Test func receiptsSurviveTheUserInfoDictionary() throws {
    let keys = [ChunkKey(noteID: noteID, sequence: 0), ChunkKey(noteID: UUID(), sequence: 4)]
    let userInfo = ChunkKey.receiptUserInfo(for: keys)
    #expect(PropertyListSerialization.propertyList(userInfo, isValidFor: .binary))
    #expect(ChunkKey.receipts(in: userInfo) == keys)
    #expect(ChunkKey.receipts(in: ["other": 1]).isEmpty)
  }
}
