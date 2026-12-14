import CaptureKit
import WristKitTestSupport

/// Stands in for the Watch speaker: remembers each play, whether the
/// microphone was already capturing when it played, and can fail or wait to
/// be let go.
actor ScriptedStartSound: StartSound {
  struct Failure: Error {}

  private let source: ScriptedAudioSource
  private let fails: Bool
  private let holds: Bool
  private var release: CheckedContinuation<Void, Never>?
  private(set) var plays = 0
  private(set) var microphoneWasRunningDuringPlay: Bool?
  var isPlaying: Bool { release != nil }

  init(source: ScriptedAudioSource, fails: Bool = false, holds: Bool = false) {
    self.source = source
    self.fails = fails
    self.holds = holds
  }

  func play() async throws {
    plays += 1
    microphoneWasRunningDuringPlay = await source.isRunning
    if fails { throw Failure() }
    if holds { await withCheckedContinuation { release = $0 } }
  }

  func finish() {
    release?.resume()
    release = nil
  }
}
