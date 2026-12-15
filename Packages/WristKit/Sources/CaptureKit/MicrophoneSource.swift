#if os(watchOS) || os(iOS)
  import AVFAudio
  import NoteKit
  import os

  /// The Watch microphone as an `AudioSource`. Activates a play-and-record
  /// audio session (kept alive in the background by the `audio` background
  /// mode) and resamples the input to the `ChunkFormat`'s mono sample rate.
  public actor MicrophoneSource: AudioSource {
    public enum MicrophoneError: Error {
      case noInput
      case unsupportedFormat
    }

    private struct Capture {
      let engine: AVAudioEngine
      let continuation: AsyncStream<CapturedBuffer>.Continuation
      let pump: Task<Void, Never>
    }

    /// One tap buffer, copied out of the audio thread, with when it was
    /// captured on the host clock (nil when the tap gave no valid host time).
    private struct CapturedBuffer: Sendable {
      let samples: [Float]
      let capturedAtSeconds: Double?
    }

    private var capture: Capture?
    private let logger = Logger(category: "Microphone")

    public init() {}

    public func start(
      format: ChunkFormat,
      deliver: @escaping @Sendable (AudioFrames) async -> Void
    ) async throws {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .default, options: [])
      try session.setActive(true)

      let engine = AVAudioEngine()
      let input = engine.inputNode
      let inputFormat = input.outputFormat(forBus: 0)
      guard inputFormat.channelCount > 0, inputFormat.sampleRate > 0 else {
        throw MicrophoneError.noInput
      }
      guard
        let tapFormat = AVAudioFormat(
          commonFormat: .pcmFormatFloat32, sampleRate: inputFormat.sampleRate, channels: 1,
          interleaved: false),
        let chunkFormat = AVAudioFormat(
          commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate,
          channels: AVAudioChannelCount(format.channelCount), interleaved: false)
      else { throw MicrophoneError.unsupportedFormat }

      guard let resampler = Resampler(from: tapFormat, to: chunkFormat) else {
        throw MicrophoneError.unsupportedFormat
      }

      let (stream, continuation) = AsyncStream.makeStream(
        of: CapturedBuffer.self, bufferingPolicy: .unbounded)
      let logger = logger
      let sampleRate = inputFormat.sampleRate
      let pump = Task {
        var gaps = MicrophoneGaps()
        for await captured in stream {
          if let capturedAt = captured.capturedAtSeconds,
            let gap = gaps.buffer(
              capturedAtSeconds: capturedAt, frames: captured.samples.count,
              sampleRate: sampleRate)
          {
            logger.notice("Microphone gap of \(gap) ms")
          }
          do {
            await deliver(AudioFrames(samples: try resampler.convert(captured.samples)))
          } catch {
            logger.fault("Dropped \(captured.samples.count) microphone frames: \(error)")
          }
        }
        logger.notice(
          "Microphone captured \(gaps.capturedMilliseconds) ms with \(gaps.longGaps) gaps over 1 s, longest gap \(gaps.longestMilliseconds) ms, \(gaps.missingMilliseconds) ms missing in all"
        )
      }
      do {
        try input.installAudioTap(
          onBus: 0, bufferSize: AVAudioFrameCount(inputFormat.sampleRate / 5), format: tapFormat
        ) { buffer, time in
          guard case .float(let channel) = buffer.channelData(0) else { return }
          let samples = channel.withUnsafeBufferPointer { Array($0) }
          let capturedAt =
            time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime) : nil
          continuation.yield(CapturedBuffer(samples: samples, capturedAtSeconds: capturedAt))
        }
        try engine.start()
      } catch {
        input.removeTap(onBus: 0)
        continuation.finish()
        do {
          try session.setActive(false)
        } catch {
          logger.error("Audio session did not deactivate: \(error)")
        }
        throw error
      }
      capture = Capture(engine: engine, continuation: continuation, pump: pump)
    }

    public func stop() async {
      guard let capture else { return }
      self.capture = nil
      capture.engine.inputNode.removeTap(onBus: 0)
      capture.engine.stop()
      capture.continuation.finish()
      await capture.pump.value
      do {
        try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      } catch {
        logger.error("Audio session did not deactivate: \(error)")
      }
    }
  }

  /// Turns microphone samples into Chunk-rate samples, keeping converter state
  /// across buffers so the resampled stream stays continuous.
  private final class Resampler {
    enum ResampleError: Error {
      case bufferUnavailable
    }

    private let converter: AVAudioConverter
    private let input: AVAudioFormat
    private let output: AVAudioFormat

    init?(from input: AVAudioFormat, to output: AVAudioFormat) {
      guard let converter = AVAudioConverter(from: input, to: output) else { return nil }
      self.converter = converter
      self.input = input
      self.output = output
    }

    func convert(_ samples: [Float]) throws -> [Float] {
      guard
        let source = AVAudioPCMBuffer(
          pcmFormat: input, frameCapacity: AVAudioFrameCount(samples.count)),
        let sourceChannel = source.floatChannelData?[0]
      else { throw ResampleError.bufferUnavailable }
      source.frameLength = AVAudioFrameCount(samples.count)
      for (offset, sample) in samples.enumerated() {
        sourceChannel[offset] = sample
      }

      let ratio = output.sampleRate / input.sampleRate
      let capacity = AVAudioFrameCount((Double(samples.count) * ratio).rounded(.up)) + 64
      guard let target = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
        throw ResampleError.bufferUnavailable
      }
      var pending: AVAudioPCMBuffer? = source
      var conversionError: NSError?
      let status = converter.convert(to: target, error: &conversionError) { _, inputStatus in
        guard let buffer = pending else {
          inputStatus.pointee = .noDataNow
          return nil
        }
        pending = nil
        inputStatus.pointee = .haveData
        return buffer
      }
      if status == .error, let conversionError { throw conversionError }
      guard let targetChannel = target.floatChannelData?[0] else { return [] }
      return Array(UnsafeBufferPointer(start: targetChannel, count: Int(target.frameLength)))
    }
  }
#endif
