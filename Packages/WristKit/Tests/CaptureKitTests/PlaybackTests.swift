import CaptureKit
import Foundation
import TestScratch
import Testing
import WristKitTestSupport

/// A clip and a Recording share the audio session, and capture comes first:
/// nothing plays from just before the microphone opens until the Recording
/// and its Undo window are over, whatever started it.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct PlaybackTests {
  let source = ScriptedAudioSource()
  let playback = ScriptedPlayback()
  let clock = TestClock()
  let session: RecordingSession

  init() {
    session = RecordingSession(
      source: ListeningSource(source: source, playback: playback), recordedOn: .watch,
      transport: InMemoryTransport(), store: ChunkStore(directory: TestScratch.path("Chunks")),
      playback: playback, microphoneAllowed: { true }, clock: clock)
  }

  func eventually(_ condition: () -> Bool) async {
    for _ in 0..<2_000 where !condition() {
      try? await Task.sleep(for: .milliseconds(1))
    }
  }

  @Test func startingStopsTheClipBeforeTheMicrophoneOpens() async {
    #expect(playback.play())

    await session.start(mode: .memo)

    #expect(playback.playedAsMicrophoneOpened == [false])
    #expect(!playback.play())
  }

  @Test func nothingPlaysInTheUndoWindowSoUndoKeepsTheMicrophone() async {
    await session.start(mode: .memo)
    await session.stop()

    #expect(!playback.play())
    await session.undo()

    #expect(!playback.isPlaying)
    #expect(!playback.play())
    #expect(await source.isRunning)
  }

  @Test func resumingAfterAnInterruptionFindsNothingPlaying() async {
    await session.start(mode: .memo)
    await session.interrupt()
    await eventually { if case .interrupted = session.screen { true } else { false } }

    #expect(!playback.play())
    await session.resume()

    #expect(playback.playedAsMicrophoneOpened == [false, false])
    #expect(!playback.play())
  }

  @Test func clipsPlayAgainOnceTheUndoWindowIsOver() async {
    await session.start(mode: .memo)
    await session.stop()
    clock.advance(by: RecordingSession.undoWindow)
    await eventually { session.screen == .ready }

    #expect(playback.play())
  }

  @Test func aStartThatFailsLetsClipsPlayAgain() async {
    await source.failNextStart()

    await session.start(mode: .memo)

    #expect(session.screen == .ready)
    #expect(playback.play())
  }

  /// A Control tapped twice: the second start neither fails the first nor
  /// lets a clip play over it.
  @Test func aSecondStartWhileOneIsUnderWayIsIgnored() async {
    async let first: Void = session.start(mode: .memo)
    async let second: Void = session.start(mode: .memo)
    _ = await (first, second)

    #expect(playback.playedAsMicrophoneOpened == [false])
    #expect(session.problem == nil)
    #expect(!playback.play())
  }
}
