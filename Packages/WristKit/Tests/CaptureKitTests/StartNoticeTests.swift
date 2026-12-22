import CaptureKit
import Foundation
import NoteKit
import TestScratch
import Testing
import TransferKit
import WristKitTestSupport

/// The meeting start sound: it plays before capture, by default and only in
/// meeting Mode, and the Recording says whether it was given.
@Suite(.timeLimit(.minutes(1)))
struct StartNoticeTests {
  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let clock = TestClock()
  let store = ChunkStore(
    directory: TestScratch.path("StartNoticeTests"))

  /// The Wearer's settings, with the start sound on or off: the name of
  /// their suite, which the Recorder opens at each start as the app does.
  static func settings(soundOn: Bool = true) -> String {
    let name = "StartNoticeTests-\(UUID())"
    RecordingNotice.setPlaysStartSound(soundOn, in: defaults(name))
    return name
  }

  static func defaults(_ name: String) -> UserDefaults {
    UserDefaults(suiteName: name) ?? .standard
  }

  func recorder(sound: (any StartSound)?, settings: String = Self.settings()) -> Recorder {
    Recorder(
      source: source, transport: transport, store: store, startSound: sound,
      playsStartSound: { RecordingNotice.playsStartSound(during: $0, in: Self.defaults(settings)) },
      clock: clock)
  }

  func record(_ recorder: Recorder, mode: Mode, seconds: Double = 65) async throws -> [Chunk] {
    _ = try await recorder.start(mode: mode)
    await source.emit(seconds: seconds)
    await recorder.stop()
    clock.advance(by: .seconds(3))
    _ = await transport.finalChunk()
    return transport.sent
  }

  @Test func aMeetingPlaysTheStartSoundBeforeCaptureAndEveryChunkSaysNoticeWasGiven() async throws {
    let sound = ScriptedStartSound(source: source)

    let chunks = try await record(recorder(sound: sound), mode: .meeting)

    #expect(await sound.plays == 1)
    #expect(await sound.microphoneWasRunningDuringPlay == false)
    #expect(chunks.count == 3)
    #expect(chunks.allSatisfy { $0.metadata.recording.noticeGiven })
  }

  @Test(arguments: [Mode.memo, .lecture, .auto])
  func otherModesPlayNothingAndGiveNoNotice(mode: Mode) async throws {
    let sound = ScriptedStartSound(source: source)

    let chunks = try await record(recorder(sound: sound), mode: mode, seconds: 5)

    #expect(await sound.plays == 0)
    #expect(chunks.allSatisfy { !$0.metadata.recording.noticeGiven })
  }

  @Test func turningTheStartSoundOffPlaysNothingAndGivesNoNotice() async throws {
    let sound = ScriptedStartSound(source: source)

    let chunks = try await record(
      recorder(sound: sound, settings: Self.settings(soundOn: false)), mode: .meeting, seconds: 5)

    #expect(await sound.plays == 0)
    #expect(chunks.allSatisfy { !$0.metadata.recording.noticeGiven })
  }

  @Test func theSettingIsReadAtEachStart() async throws {
    let sound = ScriptedStartSound(source: source)
    let settings = Self.settings(soundOn: false)
    let recorder = recorder(sound: sound, settings: settings)

    _ = try await record(recorder, mode: .meeting, seconds: 1)
    #expect(await sound.plays == 0)
    RecordingNotice.setPlaysStartSound(true, in: Self.defaults(settings))
    _ = try await record(recorder, mode: .meeting, seconds: 1)
    #expect(await sound.plays == 1)
  }

  @Test func aSoundThatFailsDoesNotStopTheRecordingButNoNoticeIsRecorded() async throws {
    let sound = ScriptedStartSound(source: source, fails: true)

    let chunks = try await record(recorder(sound: sound), mode: .meeting, seconds: 5)

    #expect(await sound.plays == 1)
    #expect(chunks.map(\.metadata.durationMilliseconds) == [5_000])
    #expect(chunks.allSatisfy { !$0.metadata.recording.noticeGiven })
  }

  @Test func noNoticeIsClaimedWhenThereIsNoSpeakerToPlayOn() async throws {
    let chunks = try await record(recorder(sound: nil), mode: .meeting, seconds: 5)

    #expect(chunks.allSatisfy { !$0.metadata.recording.noticeGiven })
  }

  @Test func noticeSurvivesPauseAndTheChunksSentAfterARelaunch() async throws {
    let sound = ScriptedStartSound(source: source)
    let recorder = recorder(sound: sound)
    _ = try await recorder.start(mode: .meeting)
    await source.emit(seconds: 45)
    await recorder.pause()
    #expect(try await recorder.resume())
    await source.emit(seconds: 5)
    #expect(transport.sent.map(\.metadata.recording.noticeGiven) == [true, true])

    let relaunchedTransport = InMemoryTransport()
    let relaunched = Recorder(
      source: ScriptedAudioSource(), transport: relaunchedTransport, store: store, clock: clock)
    try await relaunched.recoverStoredRecordings()

    let chunks = relaunchedTransport.sent
    #expect(chunks.last?.metadata.isFinal == true)
    #expect(chunks.allSatisfy { $0.metadata.recording.noticeGiven })
  }

  @Test func aSecondStartWhileTheSoundIsPlayingIsRefused() async throws {
    let sound = ScriptedStartSound(source: source, holds: true)
    let recorder = recorder(sound: sound)
    let first = Task { try await recorder.start(mode: .meeting) }
    while !(await sound.isPlaying) { await Task.yield() }

    await #expect(throws: Recorder.RecorderError.alreadyRecording) {
      try await recorder.start(mode: .memo)
    }
    await sound.finish()
    let noteID = try await first.value
    #expect(await recorder.phase == .recording(noteID: noteID))
  }
}
