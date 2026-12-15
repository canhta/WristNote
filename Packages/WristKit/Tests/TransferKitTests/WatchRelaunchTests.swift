import CaptureKit
import Foundation
import NoteKit
import Testing
import TransferKit
import WristKitTestSupport

/// The Watch app is killed and relaunched: a Chunk the iPhone has not
/// receipted must go out again, whatever happened to its first transfer.
@Suite(.timeLimit(.minutes(1)))
struct WatchRelaunchTests {
  let clock = TestClock()
  let store: ChunkStore
  let phoneInbox: ChunkInbox
  let source = ScriptedAudioSource()

  init() {
    let root = FileManager.default.temporaryDirectory
      .appending(path: "WatchRelaunchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    store = ChunkStore(directory: root.appending(path: "Watch"))
    phoneInbox = ChunkInbox(directory: root.appending(path: "Phone"))
  }

  /// A Watch app launch: a sender over a fresh session, and a recorder using it.
  func launch() -> (session: InMemorySession, sender: ChunkSender, recorder: Recorder) {
    let session = InMemorySession()
    let store = store
    let sender = ChunkSender(session: session, clock: clock, receiptTimeout: .seconds(60)) {
      try store.acknowledge($0)
    }
    let recorder = Recorder(source: source, transport: sender, store: store, clock: clock)
    return (session, sender, recorder)
  }

  func recordAndStop(_ recorder: Recorder, seconds: Double) async throws -> UUID {
    let noteID = try await recorder.start()
    await source.emit(seconds: seconds)
    await recorder.stop()
    clock.advance(by: .seconds(3))
    return noteID
  }

  func isOnWatch(_ key: ChunkKey) -> Bool {
    FileManager.default.fileExists(atPath: store.fileURL(for: key).path(percentEncoded: false))
  }

  @Test func aChunkWithNoReceiptIsSentAgainAfterTheWatchRelaunches() async throws {
    let first = launch()
    first.sender.sessionActivated(outstanding: [])
    let noteID = try await recordAndStop(first.recorder, seconds: 65)
    await first.session.waitForTransfers(3)
    for chunk in first.session.transfers { first.sender.transferFinished(chunk, error: nil) }
    let keys = (0..<3).map { ChunkKey(noteID: noteID, sequence: $0) }
    #expect(keys.allSatisfy(isOnWatch))

    let second = launch()
    try await second.recorder.recoverStoredRecordings()
    second.sender.sessionActivated(outstanding: [])

    #expect(second.session.transfers.map(\.metadata.key) == keys)
    let receiver = ChunkReceiver(inbox: phoneInbox, receipts: ReceiptRelay(sender: second.sender))
    for chunk in second.session.transfers {
      _ = try receiver.receive(file: chunk.file, metadata: chunk.metadata.transferMetadata)
    }
    #expect(keys.allSatisfy { !isOnWatch($0) })
    #expect(try phoneInbox.progress(noteID: noteID)?.isComplete == true)
  }

  @Test func aTransferTheSessionStillHoldsIsNotQueuedASecondTime() async throws {
    let first = launch()
    first.sender.sessionActivated(outstanding: [])
    let noteID = try await recordAndStop(first.recorder, seconds: 65)
    await first.session.waitForTransfers(3)

    let second = launch()
    try await second.recorder.recoverStoredRecordings()
    let stillQueued = first.session.transfers[1]
    second.sender.sessionActivated(outstanding: [stillQueued])

    #expect(second.session.transfers.map(\.metadata.sequence) == [0, 2])
    #expect(second.session.transfers.allSatisfy { $0.metadata.recording.noteID == noteID })
    #expect(second.sender.progress(noteID: noteID)?.sentChunks == 3)
  }
}
