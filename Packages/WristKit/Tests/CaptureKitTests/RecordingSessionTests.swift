import CaptureKit
import Foundation
import NoteKit
import Synchronization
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
    notice: UserDefaults = Self.noticeSeen()
  ) -> RecordingSession {
    RecordingSession(
      source: source, recordedOn: recordedOn, transport: transport, store: store,
      battery: battery, feedback: feedback, microphoneAllowed: { microphoneAllowed },
      etiquetteSettings: notice, clock: clock, now: now)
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
    #expect(session.problem?.key == "Can't resume during a call.")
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

  @Test(arguments: [Mode.auto, .meeting, .lecture])
  func theFirstRecordingThatMayHearOthersExplainsEtiquetteBeforeTheMicrophoneOpens(mode: Mode)
    async
  {
    let notice = Self.noticeUnseen()
    let session = session(notice: notice)

    await session.start(mode: mode)

    #expect(session.explainsEtiquette)
    #expect(session.screen == .ready)
    #expect(feedback.actions.isEmpty)

    await session.acknowledgeEtiquette()

    #expect(!session.explainsEtiquette)
    guard case .recording = session.screen else {
      Issue.record("not recording after Got it: \(session.screen)")
      return
    }
    #expect(session.mode == mode)
    #expect(feedback.actions.count == 1)
    #expect(!RecordingNotice.explainsEtiquette(before: mode, in: notice))
  }

  @Test func dismissingTheEtiquetteStartsNothingAndExplainsItAgainNextTime() async {
    let session = session(notice: Self.noticeUnseen())

    await session.start(mode: .meeting)
    session.dismissEtiquette()

    #expect(!session.explainsEtiquette)
    #expect(session.screen == .ready)
    #expect(feedback.actions.isEmpty)
    await session.acknowledgeEtiquette()
    #expect(session.screen == .ready)

    await session.start(mode: .meeting)
    #expect(session.explainsEtiquette)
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
    #expect(session.problem?.key == "Can't save Recordings.")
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
