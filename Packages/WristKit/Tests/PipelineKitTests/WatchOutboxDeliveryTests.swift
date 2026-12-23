import DestinationKit
import Foundation
import NoteKit
import PipelineKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// A ready Note on its way to the Watch with the clips that replay its
/// Evidence, through the iPhone's outbox and a stand-in for WCSession.
@Suite struct WatchOutboxDeliveryTests {
  @Test func aNoteMadeBeforeTheSessionActivatesReachesTheWatchWithItsEvidence() async throws {
    let session = InMemoryWatchSession(reach: .notActivated)
    let outbox = WatchOutbox(session: session, directory: TestScratch.path("WatchOutbox"))
    let audio = TestScratch.path("recording.m4a")
    try Fixture.writeTone(to: audio, milliseconds: 4_000)
    let evidence = Evidence(segmentIDs: [0], timestampMilliseconds: 1_000)
    let replay = try #require(
      EvidenceReplay(
        evidence: evidence,
        segments: [
          Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 4_000, text: "Words.")
        ],
        recordingMilliseconds: 4_000))
    let note = Delivery(
      noteID: UUID(), recordedAt: .now, title: "Deck", oneLiner: "Send it.", mode: .memo,
      isPartial: false, items: [],
      evidence: DeliveredEvidence(audio: audio, replays: [0: replay]))

    await outbox.send(note)
    #expect(session.queued.isEmpty && session.files.isEmpty)
    session.reach = .watchApp
    outbox.sessionActivated()

    #expect(session.queued.compactMap { WatchNote(userInfo: $0)?.noteID } == [note.noteID])
    let clip = try #require(session.files.first)
    #expect(session.files.count == 1)
    #expect(
      EvidenceClipKey(transferMetadata: clip.metadata)
        == EvidenceClipKey(noteID: note.noteID, item: 0))
    #expect(FileManager.default.fileExists(atPath: clip.url.path(percentEncoded: false)))
  }
}
