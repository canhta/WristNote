#if DEBUG
  import CaptureKit
  import Foundation

  /// The simulator's CoreAudio deadlocks on a Mac that is locked, and its
  /// microphone asks for permission, so launching
  /// with `-silentMicrophone` records silence instead of opening the microphone.
  /// Adding `-murmur` records a soft tone that rises and falls like speech
  /// instead, so the voice ring has a level to show in screenshots.
  actor SilentSource: AudioSource {
    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains("-silentMicrophone") }
    static var murmurs: Bool { ProcessInfo.processInfo.arguments.contains("-murmur") }

    private var feed: Task<Void, Never>?

    func start(
      format: ChunkFormat,
      deliver: @escaping @Sendable (AudioFrames) async -> Void
    ) async throws {
      let frames = Int(format.sampleRate / 10)
      let rate = format.sampleRate
      let murmurs = Self.murmurs
      feed = Task {
        var buffer = 0
        while !Task.isCancelled {
          let loudness = murmurs ? Float(0.08 + 0.22 * abs(sin(Double(buffer) * 0.7))) : 0
          let samples = (0..<frames).map { index in
            loudness * Float(sin(2 * Double.pi * 220 * Double(buffer * frames + index) / rate))
          }
          buffer += 1
          await deliver(AudioFrames(samples: samples))
          try? await Task.sleep(for: .milliseconds(100))
        }
      }
    }

    func stop() async {
      feed?.cancel()
      feed = nil
    }
  }
#endif
