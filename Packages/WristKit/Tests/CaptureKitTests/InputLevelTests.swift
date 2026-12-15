import CaptureKit
import Foundation
import Synchronization
import Testing
import WristKitTestSupport

@Suite struct InputLevelTests {
  func tone(amplitude: Float, count: Int = 1_600) -> [Float] {
    (0..<count).map { amplitude * Float(sin(2 * Double.pi * 440 * Double($0) / 16_000)) }
  }

  @Test func silenceIsZero() {
    #expect(InputLevel.of([Float](repeating: 0, count: 1_600)) == 0)
    #expect(InputLevel.of([]) == 0)
  }

  @Test func aFullScaleVoiceIsNearlyOne() {
    #expect(InputLevel.of(tone(amplitude: 1)) > 0.9)
    #expect(InputLevel.of(tone(amplitude: 1)) <= 1)
  }

  @Test func louderIsHigher() {
    let whisper = InputLevel.of(tone(amplitude: 0.01))
    let speech = InputLevel.of(tone(amplitude: 0.1))
    let shout = InputLevel.of(tone(amplitude: 0.8))
    #expect(whisper < speech)
    #expect(speech < shout)
    #expect(whisper > 0)
  }

  @Test func soundBelowTheFloorIsZero() {
    #expect(InputLevel.of(tone(amplitude: 0.000_1)) == 0)
  }
}

@Suite(.timeLimit(.minutes(1)))
struct RecorderInputLevelTests {
  final class Levels: Sendable {
    private let values = Mutex<[Double]>([])
    func append(_ level: Double) { values.withLock { $0.append(level) } }
    var all: [Double] { values.withLock { $0 } }
  }

  let source = ScriptedAudioSource()
  let transport = InMemoryTransport()
  let clock = TestClock()
  let levels = Levels()
  let recorder: Recorder

  init() {
    let levels = levels
    recorder = Recorder(
      source: source, transport: transport,
      store: ChunkStore(
        directory: FileManager.default.temporaryDirectory
          .appending(path: "RecorderInputLevelTests-\(UUID().uuidString)")),
      clock: clock, inputLevel: { levels.append($0) })
  }

  @Test func theLevelOfEachBufferIsReportedWhileRecording() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 1, bufferFrames: 1_600)
    #expect(levels.all.count == 10)
    #expect(levels.all.allSatisfy { $0 > 0.5 })
  }

  @Test func pausingDropsTheLevelToSilenceAndReportsNoMore() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 0.2, bufferFrames: 1_600)
    await recorder.pause()
    let afterPause = levels.all.count
    await source.emit(seconds: 1, bufferFrames: 1_600)
    #expect(levels.all.last == 0)
    #expect(levels.all.count == afterPause)
  }

  @Test func stoppingDropsTheLevelToSilence() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 0.2, bufferFrames: 1_600)
    await recorder.stop()
    #expect(levels.all.last == 0)
  }

  @Test func anInterruptionDropsTheLevelToSilenceOnce() async throws {
    _ = try await recorder.start()
    await source.emit(seconds: 0.2, bufferFrames: 1_600)
    let beforeInterruption = levels.all.count
    await recorder.interrupt()
    #expect(levels.all.count == beforeInterruption + 1)
    #expect(levels.all.last == 0)
  }

  @Test func leavingAnythingButRecordingReportsNoLevel() async throws {
    _ = try await recorder.start()
    await recorder.pause()
    let afterPause = levels.all.count
    await recorder.interrupt()
    await recorder.stop()
    #expect(levels.all.count == afterPause)
  }
}
