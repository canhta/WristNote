#if DEBUG
  import CaptureKit
  import Foundation

  /// The simulator's CoreAudio deadlocks on a Mac that is locked, so launching
  /// with `-silentMicrophone` records silence instead of opening the microphone.
  actor SilentSource: AudioSource {
    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains("-silentMicrophone") }

    private var feed: Task<Void, Never>?

    func start(
      format: ChunkFormat,
      deliver: @escaping @Sendable (AudioFrames) async -> Void
    ) async throws {
      let frames = Int(format.sampleRate / 10)
      feed = Task {
        while !Task.isCancelled {
          await deliver(AudioFrames(samples: [Float](repeating: 0, count: frames)))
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
