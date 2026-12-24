#if os(iOS) || os(macOS)
  import AVFoundation
  import NoteKit
  import Speech

  /// The Speech framework, on the device, while the Recording runs
  /// (ADR-0015): `SpeechTranscriber` for English and `DictationTranscriber`
  /// for Vietnamese, as in `SpeechAnalyzerTranscriber`, with their guesses
  /// reported as they form. A model the device lacks is downloaded first, and
  /// the audio waits for it.
  /// Sources: developer.apple.com/documentation/speech/speechanalyzer
  /// (`start(inputSequence:)`, `finalizeAndFinishThroughEndOfInput()`,
  /// `bestAvailableAudioFormat(compatibleWith:considering:)`),
  /// .../speechtranscriber/preset/progressivetranscription,
  /// .../dictationtranscriber/preset/progressivelongdictation.
  public struct SpeechLiveTranscriber: LiveTranscriber {
    private let language: SpokenLanguage

    public init(language: SpokenLanguage) {
      self.language = language
    }

    public func hear(
      _ audio: AsyncStream<[Float]>, sampleRate: Double
    ) -> AsyncThrowingStream<LiveTranscriberEvent, any Error> {
      AsyncThrowingStream { continuation in
        let work = Task {
          do {
            try await transcribe(audio, sampleRate: sampleRate) { continuation.yield($0) }
            continuation.finish()
          } catch {
            continuation.finish(throwing: error)
          }
        }
        continuation.onTermination = { _ in work.cancel() }
      }
    }

    private func transcribe(
      _ audio: AsyncStream<[Float]>, sampleRate: Double,
      report: @escaping @Sendable (LiveTranscriberEvent) -> Void
    ) async throws {
      switch language {
      case .english:
        guard SpeechTranscriber.isAvailable,
          let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale)
        else { throw EngineError.unsupportedLanguage }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        try await run(transcriber, on: audio, sampleRate: sampleRate, report: report) {
          for try await result in transcriber.results {
            let text = String(result.text.characters)
            report(result.isFinal ? .final(text) : .guess(text))
          }
        }
      case .vietnamese:
        guard
          let locale = await DictationTranscriber.supportedLocale(equivalentTo: language.locale)
        else { throw EngineError.unsupportedLanguage }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
        try await run(transcriber, on: audio, sampleRate: sampleRate, report: report) {
          for try await result in transcriber.results {
            let text = String(result.text.characters)
            report(result.isFinal ? .final(text) : .guess(text))
          }
        }
      }
    }

    private func run(
      _ module: any SpeechModule, on audio: AsyncStream<[Float]>, sampleRate: Double,
      report: @Sendable (LiveTranscriberEvent) -> Void,
      follow: @escaping @Sendable () async throws -> Void
    ) async throws {
      if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
        report(.downloading)
        try await request.downloadAndInstall()
      }
      guard
        let captured = AVAudioFormat(
          commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
        let wanted = await SpeechAnalyzer.bestAvailableAudioFormat(
          compatibleWith: [module], considering: captured),
        // The Speech models take the Chunks' own rate, so only the sample
        // type changes.
        wanted.sampleRate == sampleRate,
        let converter = AVAudioConverter(from: captured, to: wanted)
      else { throw EngineError.unsupportedLanguage }
      let analyzer = SpeechAnalyzer(modules: [module])
      let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
      try await withTaskCancellationHandler {
        try await withThrowingTaskGroup(of: Void.self) { group in
          group.addTask { try await follow() }
          try await analyzer.start(inputSequence: inputs)
          report(.listening)
          for await samples in audio {
            if let buffer = try Self.buffer(samples, from: captured, with: converter) {
              input.yield(AnalyzerInput(buffer: buffer))
            }
          }
          input.finish()
          try await analyzer.finalizeAndFinishThroughEndOfInput()
          try await group.waitForAll()
        }
      } onCancel: {
        input.finish()
        Task { await analyzer.cancelAndFinishNow() }
      }
    }

    private static func buffer(
      _ samples: [Float], from captured: AVAudioFormat, with converter: AVAudioConverter
    ) throws -> AVAudioPCMBuffer? {
      let count = AVAudioFrameCount(samples.count)
      guard count > 0,
        let source = AVAudioPCMBuffer(pcmFormat: captured, frameCapacity: count),
        let channel = source.floatChannelData?[0],
        let target = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: count)
      else { return nil }
      channel.update(from: samples, count: samples.count)
      source.frameLength = count
      try converter.convert(to: target, from: source)
      return target
    }
  }
#endif
