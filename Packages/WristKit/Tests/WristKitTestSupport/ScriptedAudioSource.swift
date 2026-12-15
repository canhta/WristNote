import CaptureKit
import Foundation

/// Stands in for the microphone: the test decides how many seconds of audio
/// arrive and when. `emit` returns once the Recorder has taken every buffer.
public actor ScriptedAudioSource: AudioSource {
  public struct StartFailure: Error {}

  private var failsToStart: Bool
  private var deliver: (@Sendable (AudioFrames) async -> Void)?
  private var sampleRate = 0.0
  private var emittedFrames = 0
  private var holdsNextStop = false
  private var heldStop: CheckedContinuation<Void, Never>?
  public private(set) var isRunning = false

  public init(failsToStart: Bool = false) {
    self.failsToStart = failsToStart
  }

  public func start(
    format: ChunkFormat,
    deliver: @escaping @Sendable (AudioFrames) async -> Void
  ) async throws {
    if failsToStart {
      failsToStart = false
      throw StartFailure()
    }
    self.deliver = deliver
    sampleRate = format.sampleRate
    isRunning = true
  }

  /// Makes the next `start` fail, as when a call still holds the microphone.
  public func failNextStart() {
    failsToStart = true
  }

  /// Makes the next `stop` wait until `releaseStop()`, as the real
  /// microphone's stop does while the audio engine winds down. Lets a test
  /// see what the Recorder does while it is suspended in `stop`.
  public func holdNextStop() {
    holdsNextStop = true
  }

  public func releaseStop() {
    heldStop?.resume()
    heldStop = nil
  }

  public func stop() async {
    deliver = nil
    isRunning = false
    if holdsNextStop {
      holdsNextStop = false
      await withCheckedContinuation { heldStop = $0 }
    }
  }

  /// Delivers `seconds` of a 440 Hz tone in odd-sized buffers, so Chunk
  /// boundaries fall in the middle of a buffer.
  public func emit(seconds: Double, bufferFrames: Int = 1_234) async {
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
