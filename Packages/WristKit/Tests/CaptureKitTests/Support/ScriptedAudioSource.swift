import CaptureKit
import Foundation

/// Stands in for the microphone: the test decides how many seconds of audio
/// arrive and when. `emit` returns once the Recorder has taken every buffer.
actor ScriptedAudioSource: AudioSource {
  struct StartFailure: Error {}

  private let failsToStart: Bool
  private var deliver: (@Sendable (AudioFrames) async -> Void)?
  private var sampleRate = 0.0
  private var emittedFrames = 0
  private(set) var isRunning = false

  init(failsToStart: Bool = false) {
    self.failsToStart = failsToStart
  }

  func start(
    format: ChunkFormat,
    deliver: @escaping @Sendable (AudioFrames) async -> Void
  ) async throws {
    if failsToStart { throw StartFailure() }
    self.deliver = deliver
    sampleRate = format.sampleRate
    isRunning = true
  }

  func stop() async {
    deliver = nil
    isRunning = false
  }

  /// Delivers `seconds` of a 440 Hz tone in odd-sized buffers, so Chunk
  /// boundaries fall in the middle of a buffer.
  func emit(seconds: Double, bufferFrames: Int = 1_234) async {
    guard let deliver else { return }
    var remaining = Int(seconds * sampleRate)
    while remaining > 0 {
      let count = min(bufferFrames, remaining)
      let samples = (0..<count).map { offset in
        Float(0.3 * sin(2 * Double.pi * 440 * Double(emittedFrames + offset) / sampleRate))
      }
      emittedFrames += count
      remaining -= count
      await deliver(AudioFrames(samples: samples))
    }
  }
}
