import CaptureKit
import Foundation
import NoteKit
import Synchronization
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
    directory: FileManager.default.temporaryDirectory
      .appending(path: "StartNoticeTests-\(UUID().uuidString)"))

  func recorder(
    sound: (any StartSound)?, plays: @escaping @Sendable () -> Bool = { true }
  ) -> Recorder {
    Recorder(
      source: source, transport: transport, store: store, startSound: sound,
      playsStartSound: plays, clock: clock)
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
      recorder(sound: sound, plays: { false }), mode: .meeting, seconds: 5)

    #expect(await sound.plays == 0)
    #expect(chunks.allSatisfy { !$0.metadata.recording.noticeGiven })
  }

  @Test func theSettingIsReadAtEachStart() async throws {
    let sound = ScriptedStartSound(source: source)
    let on = Mutable(false)
    let recorder = recorder(sound: sound, plays: { on.value })

    _ = try await record(recorder, mode: .meeting, seconds: 1)
    #expect(await sound.plays == 0)
    on.value = true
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

final class Mutable: Sendable {
  private let storage: Mutex<Bool>
  init(_ value: Bool) { storage = Mutex(value) }
  var value: Bool {
    get { storage.withLock { $0 } }
    set { storage.withLock { $0 = newValue } }
  }
}
