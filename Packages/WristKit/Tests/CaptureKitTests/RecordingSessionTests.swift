import CaptureKit
import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// The record screen both devices share (#118), driven through its seams: a
/// scripted microphone, an in-memory transport, a test clock and a battery
/// the test sets. Each test checks what the Wearer sees and which Chunks left.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct RecordingSessionTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let clock = TestClock()
  let battery = TestBattery()
  let feedback = RecordedFeedback()

  /// The session's wall clock, moved by the test clock.
  var now: @Sendable () -> Date {
    let clock = clock
    return {
      let offset = clock.now.offset.components
      return Date(timeIntervalSinceReferenceDate: 1_000_000)
        .addingTimeInterval(Double(offset.seconds) + Double(offset.attoseconds) / 1e18)
    }
  }

  func session(
    recordedOn: RecordingSource = .watch,
    store: ChunkStore? = ChunkStore(directory: TestScratch.path("Chunks")),
    microphoneAllowed: Bool = true,
    notice: UserDefaults = Self.noticeSeen(),
    shareEtiquetteAcknowledgement: (@MainActor () -> Void)? = nil
  ) -> RecordingSession {
    RecordingSession(
      source: source, recordedOn: recordedOn, transport: transport, store: store,
      battery: battery, feedback: feedback, microphoneAllowed: { microphoneAllowed },
      etiquetteSettings: notice, shareEtiquetteAcknowledgement: shareEtiquetteAcknowledgement,
      clock: clock, now: now)
  }

  /// Settings where the Wearer has not seen the etiquette explanation yet.
  static func noticeUnseen() -> UserDefaults {
    UserDefaults(suiteName: "RecordingSessionTests-\(UUID())") ?? .standard
  }

  /// Settings where the Wearer has seen it, so a Recording starts at once.
  static func noticeSeen() -> UserDefaults {
    let defaults = noticeUnseen()
    RecordingNotice.acknowledgeEtiquette(in: defaults)
    return defaults
  }

  /// Waits for what the session does on its own, after a timer or an alert.
  func eventually(_ condition: () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
      try? await Task.sleep(for: .milliseconds(1))
    }
  }

  @Test func undoInsideTheWindowCarriesOnTheSameRecording() async throws {
    let session = session()
    await session.start(mode: .memo)
    guard case .recording(let startedAt) = session.screen else {
      Issue.record("not recording: \(session.screen)")
      return
    }
    await source.emit(seconds: 4)
    await session.stop()
    #expect(
      session.screen == .stopped(startedAt: startedAt, undoUntil: now().addingTimeInterval(3)))

    clock.advance(by: .seconds(2))
    await session.undo()

    #expect(session.screen == .recording(startedAt: startedAt))
    clock.advance(by: .seconds(5))
    try await Task.sleep(for: .milliseconds(50))
    #expect(session.screen == .recording(startedAt: startedAt))
    #expect(transport.sent.isEmpty)
    #expect(feedback.actions.count == 3)
    #expect(feedback.actions.last == .undone)
  }

  @Test func theUndoWindowRunningOutEndsTheRecordingAndOffersNoUndo() async throws {
    let session = session()
    await session.start(mode: .memo)
    await source.emit(seconds: 4)
    await session.stop()

    clock.advance(by: .seconds(3))
    let final = await transport.finalChunk()
    await eventually { session.screen == .ready }

    #expect(session.screen == .ready)
    #expect(final.metadata.isPartial == false)
    await session.undo()
    #expect(session.screen == .ready)
  }

  /// Storage fills up during a pause: Resume says why it cannot go on, and
  /// works once there is room.
  @Test func resumingWithStorageFullSaysSo() async throws {
    let store = ChunkStore(directory: TestScratch.path("Chunks"))
    let session = session(store: store)
    await session.start(mode: .memo)
    guard case .started(let noteID) = feedback.actions.first else {
      Issue.record("not started")
      return
    }
    await source.emit(seconds: 1)
    await session.pause()
    let paused = session.screen
    let blocked = try BlockedPath(
      store.directory.appending(path: noteID.uuidString).appending(path: "1.caf"))
    await session.resume()
    #expect(session.screen == paused)
    #expect(session.problem?.key == "Not saving. Free up storage.")

    try blocked.clear()
    await session.resume()
    #expect(session.problem == nil)
    guard case .recording = session.screen else {
      Issue.record("not recording")
      return
    }
  }

  /// Storage fills up at the second Chunk: the screen says nothing is being
  /// saved, its time stands still, and both come back with the storage.
  @Test func aRecordingThatCannotBeSavedSaysSoUntilItIsAgain() async throws {
    let store = ChunkStore(directory: TestScratch.path("Chunks"))
    let session = session(store: store)
    await session.start(mode: .memo)
    guard case .started(let noteID) = feedback.actions.first else {
      Issue.record("not started")
      return
    }
    let blocked = try BlockedPath(
      store.directory.appending(path: noteID.uuidString).appending(path: "1.caf"))
    clock.advance(by: .seconds(30))
    await source.emit(seconds: 31)
    await eventually { session.screen == .notSaving(elapsed: 30) }

    #expect(session.screen == .notSaving(elapsed: 30))
    #expect(session.problem != nil)

    // Stop and Undo while storage is still full: it still says so.
    await session.stop()
    #expect(session.problem == nil)
    await source.emit(seconds: 1)
    await session.undo()
    #expect(session.screen == .notSaving(elapsed: 30))
    #expect(session.problem != nil)

    try blocked.clear()
    clock.advance(by: .seconds(2))
    await source.emit(seconds: 5)
    await eventually { session.problem == nil }
    #expect(session.screen == .recording(startedAt: now().addingTimeInterval(-30)))

    await session.stop()
    clock.advance(by: .seconds(3))
    #expect(await transport.finalChunk().metadata.isPartial)
    await eventually { session.notice != nil && session.screen == .ready }
    #expect(session.notice != nil)
  }

  /// Storage is still full at Stop, for a Recording that was running or
  /// paused: the screen says what it waits for, and with room the Recording
  /// is saved without a relaunch.
  @Test(arguments: [false, true])
  func aRecordingStoppedWithStorageFullIsSavedOnceThereIsRoom(paused: Bool) async throws {
    let store = ChunkStore(directory: TestScratch.path("Chunks"))
    let session = session(store: store)
    await session.start(mode: .memo)
    guard case .started(let noteID) = feedback.actions.first else {
      Issue.record("not started")
      return
    }
    let folder = store.directory.appending(path: noteID.uuidString)
    await source.emit(seconds: 5)
    let blocked =
      try [BlockedPath(folder.appending(path: "0.m4a"))]
      + (paused
        ? [
          BlockedPath(folder.appending(path: "1.caf")),
          BlockedPath(folder.appending(path: "1.m4a")),
        ] : [])
    if paused {
      await session.pause()
      await session.resume()
      #expect(session.problem?.key == "Not saving. Free up storage.")
    }
    await session.stop()
    if !paused { clock.advance(by: .seconds(3)) }
    await eventually { session.problem?.key == "Free up storage to finish saving." }

    #expect(session.screen == .ready)
    #expect(session.problem?.key == "Free up storage to finish saving.")
    #expect(transport.sent.isEmpty)

    for path in blocked { try path.clear() }
    while transport.sent.isEmpty {
      clock.advance(by: .seconds(2))
      try await Task.sleep(for: .milliseconds(1))
    }
    #expect(await transport.finalChunk().metadata.isPartial == false)
    await eventually { session.problem == nil }

    #expect(session.problem == nil)
    #expect(transport.sent.map(\.metadata.sequence) == (paused ? [0, 1] : [0]))
    #expect(transport.sent.map(\.metadata.durationMilliseconds) == (paused ? [5_000, 0] : [5_000]))
  }

  /// The app died with storage full and reopens before there is room, after
  /// Stop or in the middle of recording: the screen says what it waits for,
  /// and the Recording is saved once there is room.
  @Test(arguments: [false, true])
  func aRecordingFoundWithStorageStillFullIsSavedOnceThereIsRoom(stopped: Bool) async throws {
    let store = ChunkStore(directory: TestScratch.path("Chunks"))
    let killed = Recorder(
      source: source, transport: InMemoryTransport(), store: store, clock: TestClock())
    let noteID = try await killed.start()
    await source.emit(seconds: 5)
    let blocked = try BlockedPath(
      store.directory.appending(path: noteID.uuidString).appending(path: "0.m4a"))
    if stopped { await killed.finish() }

    let session = session(store: store)
    await session.prepared()
    await eventually { session.problem != nil }
    #expect(session.problem?.key == "Free up storage to finish saving.")
    #expect(transport.sent.isEmpty)

    try blocked.clear()
    while transport.sent.isEmpty {
      clock.advance(by: .seconds(2))
      try await Task.sleep(for: .milliseconds(1))
    }
    await eventually { session.problem == nil }
    #expect(session.problem == nil)
    let final = await transport.finalChunk()
    #expect(final.metadata.durationMilliseconds == 5_000)
    #expect(final.metadata.isPartial == !stopped)
  }

  /// The Wearer deletes the Note of a Recording that waits for room: nothing
  /// waits any more, and nothing of it is kept or sent.
  @Test func aDeletedNoteNoLongerWaitsForRoom() async throws {
    let store = ChunkStore(directory: TestScratch.path("Chunks"))
    let session = session(store: store)
    await session.start(mode: .memo)
    guard case .started(let noteID) = feedback.actions.first else {
      Issue.record("not started")
      return
    }
    let folder = store.directory.appending(path: noteID.uuidString)
    await source.emit(seconds: 5)
    let blocked = try BlockedPath(folder.appending(path: "0.m4a"))
    await session.stop()
    clock.advance(by: .seconds(3))
    await eventually { session.problem?.key == "Free up storage to finish saving." }
    #expect(session.problem?.key == "Free up storage to finish saving.")

    // Room comes back, but the Note goes before the next try.
    try blocked.clear()
    await session.noteDeleted(noteID)

    #expect(session.problem == nil)
    #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    clock.advance(by: .seconds(10))
    try await Task.sleep(for: .milliseconds(20))
    #expect(transport.sent.isEmpty)
  }

  /// The iPhone's pipeline has no room for a Recording's Chunks: the screen
  /// says so until it takes them.
  @Test func chunksThePipelineCannotTakeAreSaid() async {
    let session = session(recordedOn: .iPhone)
    let noteID = UUID()
    session.handOver(of: noteID, isWaiting: true)
    #expect(session.problem?.key == "Free up storage to finish saving.")
    session.handOver(of: noteID, isWaiting: false)
    #expect(session.problem == nil)
  }

  /// Storage fills up while a call holds the Recording: Resume blames the
  /// storage, not the call.
  @Test func resumingAnInterruptedRecordingWithStorageFullSaysSo() async throws {
    let store = ChunkStore(directory: TestScratch.path("Chunks"))
    let session = session(store: store)
    await session.start(mode: .memo)
    guard case .started(let noteID) = feedback.actions.first else {
      Issue.record("not started")
      return
    }
    await source.emit(seconds: 5)
    await session.interrupt()
    await eventually { if case .interrupted = session.screen { true } else { false } }
    let blocked = try BlockedPath(
      store.directory.appending(path: noteID.uuidString).appending(path: "1.caf"))

    await session.resume()
    #expect(session.problem?.key == "Not saving. Free up storage.")

    try blocked.clear()
    await session.resume()
    #expect(session.problem == nil)
    #expect(session.screen.activity == .recording)
  }

  @Test func resumingAfterAnInterruptionKeepsTheRecordedTime() async throws {
    let session = session()
    await session.start(mode: .meeting)
    await source.emit(seconds: 10)
    clock.advance(by: .seconds(10))
    await session.interrupt()
    await eventually { session.screen == .interrupted(elapsed: 10) }
    #expect(session.screen == .interrupted(elapsed: 10))

    clock.advance(by: .seconds(60))
    await session.resume()

    #expect(session.screen == .recording(startedAt: now().addingTimeInterval(-10)))
    #expect(session.notice == nil)
  }

  @Test func aCallStillHoldingTheMicrophoneKeepsTheRecordingInterrupted() async throws {
    let session = session()
    await session.start(mode: .meeting)
    await session.interrupt()
    await eventually { if case .interrupted = session.screen { true } else { false } }
    await source.failNextStart()

    await session.resume()

    #expect(session.screen == .interrupted(elapsed: 0))
    #expect(session.problem?.key == "Can’t resume during a call.")
  }

  @Test func anInterruptionLeftTooLongEndsAsAPartialNoteWithANotice() async throws {
    let session = session()
    await session.start(mode: .meeting)
    await source.emit(seconds: 5)
    await session.interrupt()
    await eventually { if case .interrupted = session.screen { true } else { false } }

    clock.advance(by: .seconds(15 * 60))
    let final = await transport.finalChunk()
    await eventually { session.screen == .ready }

    #expect(final.metadata.isPartial)
    #expect(session.screen == .ready)
    #expect(session.notice?.key == "Saved as a partial Note.")
  }

  @Test(arguments: [RecordingSource.watch, .iPhone])
  func aCriticalBatteryEndsTheRecordingWithANoticeOnEitherDevice(
    recordedOn: RecordingSource
  ) async throws {
    let session = session(recordedOn: recordedOn)
    await session.start(mode: .lecture)
    await source.emit(seconds: 5)
    clock.advance(by: RecordingSession.batteryCheckInterval)
    try await Task.sleep(for: .milliseconds(20))
    #expect(session.screen != .ready)

    battery.isCritical = true
    clock.advance(by: RecordingSession.batteryCheckInterval)
    let final = await transport.finalChunk()
    await eventually { session.screen == .ready }

    #expect(final.metadata.recording.source == recordedOn)
    #expect(session.screen == .ready)
    #expect(session.notice?.key == "Saved. Battery low.")
  }

  @Test func stoppingAPausedRecordingEndsItAtOnceWithNoUndo() async throws {
    let session = session()
    await session.start(mode: .memo)
    await source.emit(seconds: 3)
    clock.advance(by: .seconds(3))
    await session.pause()
    #expect(session.screen == .paused(elapsed: 3))

    await session.stop()

    #expect(session.screen == .ready)
    #expect(await transport.finalChunk().metadata.isFinal)
  }

  /// A Control, the Smart Stack, a complication, the iPhone's Record on
  /// Watch notification and Siri all start through `start`, often with the
  /// wrist down: nothing holds the Recording back, and the explanation shows
  /// over it.
  @Test(arguments: [Mode.auto, .meeting, .lecture])
  func theFirstRecordingThatMayHearOthersRecordsAtOnceUnderTheEtiquette(mode: Mode) async {
    let notice = Self.noticeUnseen()
    let session = session(notice: notice)

    await session.start(mode: mode)
    await source.emit(seconds: 2)

    guard case .recording = session.screen else {
      Issue.record("not recording while the etiquette shows: \(session.screen)")
      return
    }
    #expect(session.explainsEtiquette)
    #expect(session.mode == mode)
    #expect(feedback.actions.count == 1)

    session.acknowledgeEtiquette()

    #expect(!session.explainsEtiquette)
    guard case .recording = session.screen else {
      Issue.record("Got it changed the Recording: \(session.screen)")
      return
    }
    #expect(!RecordingNotice.explainsEtiquette(during: mode, in: notice))
    await session.stop()
    clock.advance(by: .seconds(5))
    await eventually { session.screen == .ready }
    #expect(await transport.finalChunk().metadata.isFinal)
  }

  @Test func dismissingTheEtiquetteKeepsRecordingAndExplainsItAgainNextTime() async {
    let session = session(notice: Self.noticeUnseen())

    await session.start(mode: .meeting)
    session.dismissEtiquette()

    #expect(!session.explainsEtiquette)
    guard case .recording = session.screen else {
      Issue.record("not recording after the etiquette closed: \(session.screen)")
      return
    }
    await session.stop()
    clock.advance(by: .seconds(5))
    await eventually { session.screen == .ready }

    await session.start(mode: .meeting)
    #expect(session.explainsEtiquette)
  }

  /// Got it on the iPhone, in onboarding or over an iPhone Recording,
  /// reaches the Watch: its open explanation closes, the next Recording
  /// shows none, and the Watch sends nothing back.
  @Test func gotItOnTheIPhoneCoversTheWatch() async {
    var sentBack = 0
    let watch = session(notice: Self.noticeUnseen()) { sentBack += 1 }
    let inbox = WatchInbox(
      receiptsArrived: { _ in }, noteArrived: { _ in }, noteDeleted: { _ in },
      settingsArrived: { _ in }, replyArrived: { _ in }, evidenceExpired: { _ in },
      promptArrived: { _ in }, deliveryArrived: { _ in }, templateNamesArrived: { _ in },
      etiquetteAcknowledged: {
        MainActor.assumeIsolated { watch.etiquetteAcknowledgedElsewhere() }
      })
    let outbox = WatchOutbox(
      session: InMemoryWatchSession(deliveringTo: inbox),
      directory: TestScratch.path("WatchOutbox"))
    let phoneNotice = Self.noticeUnseen()
    let phone = RecordingSession(
      source: ScriptedAudioSource(), recordedOn: .iPhone, transport: InMemoryTransport(),
      store: ChunkStore(directory: TestScratch.path("PhoneChunks")),
      microphoneAllowed: { true }, etiquetteSettings: phoneNotice,
      shareEtiquetteAcknowledgement: { outbox.sendEtiquetteAcknowledgement(from: phoneNotice) },
      clock: clock, now: now)

    await watch.start(mode: .meeting)
    #expect(watch.explainsEtiquette)

    phone.acknowledgeEtiquette()

    #expect(!watch.explainsEtiquette)
    await watch.stop()
    clock.advance(by: .seconds(5))
    await eventually { watch.screen == .ready }
    await watch.start(mode: .lecture)
    #expect(!watch.explainsEtiquette)
    #expect(sentBack == 0)
    guard case .recording = watch.screen else {
      Issue.record("not recording: \(watch.screen)")
      return
    }
  }

  /// Got it on the Watch is shared once with the iPhone, which takes it as
  /// its own and does not send it back to the Watch.
  @Test func gotItOnTheWatchCoversTheIPhone() async {
    let phoneNotice = Self.noticeUnseen()
    let toWatch = InMemoryWatchSession()
    let outbox = WatchOutbox(session: toWatch, directory: TestScratch.path("WatchOutbox"))
    let watch = session(notice: Self.noticeUnseen()) {
      EtiquetteAcknowledgement.receivedFromWatch(in: phoneNotice)
      outbox.sendEtiquetteAcknowledgement(from: phoneNotice)
    }

    await watch.start(mode: .meeting)
    watch.acknowledgeEtiquette()

    #expect(RecordingNotice.isEtiquetteAcknowledged(in: phoneNotice))
    #expect(!RecordingNotice.explainsEtiquette(during: .meeting, in: phoneNotice))
    #expect(toWatch.queued.isEmpty)
  }

  @Test func aMemoStartsAtOnceWithoutTheEtiquette() async {
    let session = session(notice: Self.noticeUnseen())

    await session.start(mode: .memo)

    #expect(!session.explainsEtiquette)
    guard case .recording = session.screen else {
      Issue.record("not recording: \(session.screen)")
      return
    }
  }

  @Test func aRefusedMicrophoneStartsNothing() async {
    let session = session(microphoneAllowed: false)

    await session.start()

    #expect(session.screen == .ready)
    #expect(session.problem?.key == "Allow the microphone in Settings.")
    #expect(feedback.actions.isEmpty)
  }

  @Test func withoutChunkStorageTheScreenSaysRecordingsCannotBeSaved() async {
    let session = session(store: nil)

    await session.start()

    #expect(session.screen == .ready)
    #expect(session.problem?.key == "Can’t save Recordings.")
  }
}

/// A battery the test makes critical.
@MainActor final class TestBattery: BatteryGauge {
  var isCritical = false
}

/// Remembers what the session told the app.
@MainActor final class RecordedFeedback: RecordingFeedback {
  private(set) var actions: [RecordingSession.Action] = []

  func acted(_ action: RecordingSession.Action) {
    actions.append(action)
  }

  func screenChanged(
    from old: RecordingSession.Screen, to new: RecordingSession.Screen, mode: Mode
  ) {}

  func askForNotifications() async {}
}
