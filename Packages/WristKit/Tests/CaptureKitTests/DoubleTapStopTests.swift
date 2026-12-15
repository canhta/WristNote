import CaptureKit
import Foundation
import NoteKit
import Testing
import TransferKit
import WristKitTestSupport

/// With Stop assigned to Double Tap, a stray gesture must never lose the
/// Recording: wherever Double Tap can stop, the 3-second Undo opens.
@Suite(.timeLimit(.minutes(1)))
struct DoubleTapStopTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let clock = TestClock()
  let recorder: Recorder
  let settings = DoubleTapSettings(recording: .stop, noteReady: .off, noteDetail: .off)

  init() {
    recorder = Recorder(
      source: source, transport: transport,
      store: ChunkStore(
        directory: FileManager.default.temporaryDirectory
          .appending(path: "DoubleTapStopTests-\(UUID().uuidString)")),
      clock: clock)
  }

  /// What the Watch shows for the Recorder's phase.
  func activity() async -> RecordingActivity {
    switch await recorder.phase {
    case .idle: .ready
    case .recording: .recording
    case .stopping: .undoing
    case .paused: .paused
    case .interrupted: .interrupted
    }
  }

  /// A Double Tap: presses the control the settings name for this screen.
  func doubleTap() async {
    switch settings.recording.control(during: await activity()) {
    case .stop: await recorder.stop()
    case .mark: await recorder.mark()
    case .pause: await recorder.pause()
    case .resume: _ = try? await recorder.resume()
    case nil: break
    }
  }

  @Test func aDoubleTapThatStopsOpensTheUndoAndUndoKeepsTheWholeRecording() async throws {
    let noteID = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 20)

    await doubleTap()

    #expect(await recorder.phase == .stopping(noteID: noteID))
    #expect(transport.sent.isEmpty)
    await source.emit(seconds: 1)
    #expect(await recorder.undo())
    await source.emit(seconds: 10)
    await recorder.stop()
    clock.advance(by: .seconds(3))
    _ = await transport.finalChunk()

    #expect(transport.sent.map(\.metadata.durationMilliseconds) == [30_000, 1_000])
    #expect(transport.sent.allSatisfy { $0.metadata.recording.noteID == noteID })
  }

  @Test func aSecondDoubleTapDuringTheUndoWindowDoesNotEndTheRecording() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 5)
    await doubleTap()

    await doubleTap()

    #expect(await recorder.phase == .stopping(noteID: noteID))
    #expect(await recorder.undo())
  }

  @Test func aDoubleTapNeverEndsAPausedOrInterruptedRecording() async throws {
    let noteID = try await recorder.start()
    await source.emit(seconds: 5)
    await recorder.pause()
    await doubleTap()
    #expect(await recorder.phase == .paused(noteID: noteID))

    await recorder.interrupt()
    await doubleTap()
    #expect(await recorder.phase == .interrupted(noteID: noteID))
    #expect(transport.sent.allSatisfy { !$0.metadata.isFinal })
  }
}
