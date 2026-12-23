#if DEBUG
  import CaptureKit
  import Foundation

  /// The simulator's CoreAudio deadlocks on a Mac that is locked, so launching
  /// with `-silentMicrophone` records silence instead of opening the microphone.
  /// Adding `-murmur` records a soft tone that rises and falls like speech
  /// instead, so the voice ring has a level to show in screenshots. Adding
  /// `-fullStorage` stops the audio being saved after four seconds, as full
  /// storage does, until the Recording stops.
  actor SilentSource: AudioSource {
    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains("-silentMicrophone") }
    static var murmurs: Bool { ProcessInfo.processInfo.arguments.contains("-murmur") }

    static var fillsStorage: Bool { ProcessInfo.processInfo.arguments.contains("-fullStorage") }

    private var feed: Task<Void, Never>?

    func start(
      format: ChunkFormat,
      deliver: @escaping @Sendable (AudioFrames) async -> Void
    ) async throws {
      let frames = Int(format.sampleRate / 10)
      let rate = format.sampleRate
      let murmurs = Self.murmurs
      let fillsStorage = Self.fillsStorage
      feed = Task {
        var buffer = 0
        while !Task.isCancelled {
          let loudness = murmurs ? Float(0.08 + 0.22 * abs(sin(Double(buffer) * 0.7))) : 0
          let samples = (0..<frames).map { index in
            loudness * Float(sin(2 * Double.pi * 220 * Double(buffer * frames + index) / rate))
          }
          buffer += 1
          if fillsStorage && buffer == 40 {
            Self.setRecordings(writable: false)
            // Past the open Chunk's end: the next one can't be written.
            let chunk = format.durationMilliseconds / 1_000 * Int(rate)
            await deliver(AudioFrames(samples: Array(repeating: 0, count: chunk)))
          }
          await deliver(AudioFrames(samples: samples))
          try? await Task.sleep(for: .milliseconds(100))
        }
      }
    }

    func stop() async {
      feed?.cancel()
      feed = nil
      Self.setRecordings(writable: true)
    }

    /// Whether files can be added to the folders of the Recordings kept here.
    private static func setRecordings(writable: Bool) {
      guard let recordings = try? ChunkStore.applicationSupport().directory,
        let folders = try? FileManager.default.contentsOfDirectory(
          at: recordings, includingPropertiesForKeys: nil)
      else { return }
      for folder in folders {
        try? FileManager.default.setAttributes(
          [.posixPermissions: writable ? 0o755 : 0o555],
          ofItemAtPath: folder.path(percentEncoded: false))
      }
    }
  }
#endif
