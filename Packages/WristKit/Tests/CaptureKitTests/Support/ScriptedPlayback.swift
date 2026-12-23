import CaptureKit

/// Stands in for a device's player: a clip plays unless the session holds
/// playback, and what the microphone found playing when it opened is kept.
@MainActor final class ScriptedPlayback: Playback {
  private(set) var isPlaying = false
  /// Whether a clip was playing each time the microphone opened.
  private(set) var playedAsMicrophoneOpened: [Bool] = []
  private var isHeld = false

  /// The Wearer taps play; false when the player refuses.
  @discardableResult func play() -> Bool {
    isPlaying = !isHeld
    return isPlaying
  }

  func hold() {
    isHeld = true
    isPlaying = false
  }

  func endHold() {
    isHeld = false
  }

  func microphoneOpened() {
    playedAsMicrophoneOpened.append(isPlaying)
  }
}

/// A microphone that tells the player when it opens.
struct ListeningSource: AudioSource {
  let source: any AudioSource
  let playback: ScriptedPlayback

  func start(format: ChunkFormat, deliver: @escaping @Sendable (AudioFrames) async -> Void)
    async throws
  {
    await playback.microphoneOpened()
    try await source.start(format: format, deliver: deliver)
  }

  func stop() async { await source.stop() }
}
