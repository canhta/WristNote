#if os(watchOS) || os(iOS)
  import AVFoundation
  import NoteKit
  import os

  /// Plays the `StartChime` on the Watch or iPhone speaker, or the Wearer's
  /// headphones, and returns when it has finished. The audio session is released before
  /// the microphone takes it, so the chime is not in the Recording.
  public struct AudibleStartSound: StartSound {
    public enum StartSoundError: Error {
      case noOutput
      case didNotPlay
    }

    private let logger = Logger(category: "StartSound")

    public init() {}

    public func play() async throws {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback)
      #if os(watchOS)
        // The Watch routes audio only once a session is activated this way.
        guard try await session.activate(options: []) else { throw StartSoundError.noOutput }
      #else
        try session.setActive(true)
      #endif
      defer {
        do {
          try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
          logger.error("Audio session not released after the start sound: \(error)")
        }
      }
      let player = try AVAudioPlayer(
        data: StartChime.wavData(), fileTypeHint: AVFileType.wav.rawValue)
      guard player.play() else { throw StartSoundError.didNotPlay }
      try await Task.sleep(for: .seconds(player.duration) + .milliseconds(100))
      player.stop()
    }
  }
#endif
