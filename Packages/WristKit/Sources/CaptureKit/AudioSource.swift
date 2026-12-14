/// Mono PCM samples at the `ChunkFormat`'s sample rate, in capture order.
public struct AudioFrames: Sendable {
  public let samples: [Float]

  public init(samples: [Float]) {
    self.samples = samples
  }
}

/// Where a Recording's audio comes from: the microphone on the Watch, a script
/// in tests. Frames are delivered one buffer at a time, in order, each
/// delivery awaited before the next.
public protocol AudioSource: Sendable {
  func start(
    format: ChunkFormat,
    deliver: @escaping @Sendable (AudioFrames) async -> Void
  ) async throws
  func stop() async
}
