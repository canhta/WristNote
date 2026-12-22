import CaptureKit
import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// The Watch's Notes and the Wearer's requests about them (#118), through the
/// link's seams: an in-memory user-info queue back to the iPhone and an
/// in-memory file-transfer session.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct WatchNotesTests {
  let userInfo = InMemoryUserInfoSession()
  let requests: UserInfoOutbox
  let notes: WatchNotes

  init() throws {
    userInfo.isActivated = true
    requests = UserInfoOutbox(
      session: userInfo, suiteName: "WatchNotesTests-\(UUID())", key: "pending")
    notes = WatchNotes(
      store: WatchNoteStore(file: TestScratch.path("Notes.json")),
      evidence: ClipStore(directory: try TestScratch.directory("Evidence")),
      requests: requests)
  }

  func note(_ status: NoteStatus = .ready) -> WatchNote {
    WatchNote(
      noteID: UUID(), recordedAt: .now, title: "Standup", oneLiner: "Ship Friday", mode: .meeting,
      items: [], status: status)
  }

  /// A link with no Chunk storage, as when Application Support failed.
  func linkWithoutChunkStorage(files: InMemorySession = InMemorySession()) throws
    -> WatchChunkLink
  {
    WatchChunkLink(
      files: files, chunks: nil, requests: requests, notes: notes,
      answerClips: ClipStore(directory: try TestScratch.directory("AnswerClips")),
      settingsArrived: { _ in }, promptArrived: { _ in }, templateNamesArrived: { _ in },
      etiquetteAcknowledged: {}, replyArrived: { _ in }, answerClipArrived: { _ in })
  }

  func eventually(_ condition: () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
      try? await Task.sleep(for: .milliseconds(1))
    }
  }

  @Test func aDeliveryShowsAskedUntilTheIPhoneAnswers() {
    let ready = note()
    notes.received(ready)

    notes.askForDelivery(noteID: ready.noteID, to: .reminders)

    #expect(notes.deliveryState(noteID: ready.noteID, destination: .reminders) == .asked)
    #expect(
      userInfo.sent.compactMap(DeliveryRequest.init(in:))
        == [DeliveryRequest(noteID: ready.noteID, destination: .reminders)])

    notes.deliveryArrived(
      DeliveryResult(noteID: ready.noteID, destination: .reminders, outcome: .delivered))

    #expect(notes.deliveryState(noteID: ready.noteID, destination: .reminders) == .added)
  }

  @Test func retryShowsTheNoteQueuedAndAsksTheIPhone() {
    let failed = note(.failed)
    notes.received(failed)

    notes.retry(failed)

    #expect(notes.recent.first?.status == .queued)
    #expect(userInfo.sent.compactMap(WatchNote.retry(in:)) == [failed.noteID])
  }

  @Test func deletingRemovesTheNoteAndItsEvidenceAndAsksTheIPhone() throws {
    let ready = note()
    notes.received(ready)
    let clip = TestScratch.path("clip.m4a")
    try Data("audio".utf8).write(to: clip)
    try notes.evidence.save(moving: clip, as: EvidenceClipKey(noteID: ready.noteID, item: 0))
    #expect(notes.evidenceClip(noteID: ready.noteID, item: 0) != nil)

    notes.delete(ready.noteID)

    #expect(notes.recent.isEmpty)
    #expect(notes.evidenceClip(noteID: ready.noteID, item: 0) == nil)
    #expect(userInfo.sent.compactMap(WatchNote.deletion(in:)) == [ready.noteID])
  }

  @Test func aNoteDeletedOnTheiPhoneLeavesTheWatchWithoutAskingBack() async throws {
    let ready = note()
    notes.received(ready)
    let clip = TestScratch.path("clip.m4a")
    try Data("audio".utf8).write(to: clip)
    try notes.evidence.save(moving: clip, as: EvidenceClipKey(noteID: ready.noteID, item: 0))
    let link = try linkWithoutChunkStorage()

    link.receive(userInfo: WatchNote.deletionUserInfo(noteID: ready.noteID))
    await eventually { notes.recent.isEmpty }

    #expect(notes.recent.isEmpty)
    #expect(notes.evidenceClip(noteID: ready.noteID, item: 0) == nil)
    #expect(userInfo.sent.compactMap(WatchNote.deletion(in:)).isEmpty)
  }

  @Test func aRequestMadeBeforeTheSessionActivatesGoesWhenItDoes() throws {
    userInfo.isActivated = false
    let link = try linkWithoutChunkStorage()
    let failed = note(.failed)
    notes.received(failed)

    notes.retry(failed)
    #expect(userInfo.sent.isEmpty)
    userInfo.isActivated = true
    link.sessionActivated(applicationContext: [:], outstanding: [])

    #expect(userInfo.sent.compactMap(WatchNote.retry(in:)) == [failed.noteID])
  }

  @Test func notesStillReachTheWatchWhenRecordingStorageFails() async throws {
    let files = InMemorySession()
    let link = try linkWithoutChunkStorage(files: files)
    let recording = RecordingSession(
      source: ScriptedAudioSource(), recordedOn: .watch, transport: link.sender, store: nil,
      microphoneAllowed: { true })
    let ready = note()

    link.sessionActivated(applicationContext: [:], outstanding: [])
    link.receive(userInfo: ready.userInfo)
    await eventually { !notes.recent.isEmpty }

    #expect(notes.recent.map(\.noteID) == [ready.noteID])
    #expect(recording.problem?.key == "Can’t save Recordings.")
    await recording.start()
    #expect(recording.screen == .ready)
    #expect(files.transfers.isEmpty)
  }
}
