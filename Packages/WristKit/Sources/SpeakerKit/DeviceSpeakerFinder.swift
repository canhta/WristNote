#if canImport(FluidAudio)
  import CoreML
  import EngineKit
  import FluidAudio
  import Foundation
  import PipelineKit

  /// Tells voices apart with pyannote's community-1 models on the device
  /// (ADR-0014). The models are in the app, so nothing is downloaded, and the
  /// voice prints it compares are dropped when a call returns.
  public struct DeviceSpeakerFinder: SpeakerFinder {
    public init() {}

    public func turns(in audio: URL) async throws -> [SpeakerTurn] {
      try await Self.queue.run { try await Self.find(in: audio) }
    }

    /// One Recording at a time: two at once double the memory the models take,
    /// and enough of them block every thread Core ML answers on.
    private static let queue = OneAtATime()

    private static func find(in audio: URL) async throws -> [SpeakerTurn] {
      var config = OfflineDiarizerConfig.default
      config.postProcessing.exclusiveSegments = true
      // The same turns as with the default 32, in a third of the memory: 196 MB
      // at most for 39 minutes, on a Mac. iOS ends an app in the background that
      // takes much more.
      config.segmentation.batchSize = 2
      config.embedding.batchSize = 2
      // The defaults join two people into one in a conversation of a minute or
      // two. Chosen on AMI's distant microphone (#92): speech given to the
      // right person went from 84% to 95% in a minute, and stayed at 97% in 39.
      config.clustering.threshold = 0.5
      config.clustering.warmStartFa = 0.2
      let diarizer = OfflineDiarizerManager(config: config)
      diarizer.initialize(models: try models())
      let (source, loading) = try AudioSourceFactory().makeDiskBackedSource(
        from: audio, targetSampleRate: config.segmentation.sampleRate)
      defer { source.cleanup() }
      let result: DiarizationResult
      do {
        result = try await diarizer.process(audioSource: source, audioLoadingSeconds: loading)
      } catch OfflineDiarizationError.noSpeechDetected {
        return []
      }
      let end = Double(source.sampleCount) / Double(config.segmentation.sampleRate)
      let found = result.segments
        .filter { Double($0.startTimeSeconds) < end && $0.endTimeSeconds > $0.startTimeSeconds }
        .sorted { $0.startTimeSeconds < $1.startTimeSeconds }
      guard found.count > 1 else { return [] }
      let prints = try await diarizer.embedSpans(
        audioSource: source,
        spans: found.map { Double($0.startTimeSeconds)..<min(end, Double($0.endTimeSeconds)) })
      let ids = Set(found.map(\.speakerId)).sorted()
      let turns = zip(found, prints).map { segment, print in
        VoicedTurn(
          startMilliseconds: Int(segment.startTimeSeconds * 1000),
          endMilliseconds: Int(segment.endTimeSeconds * 1000),
          voice: ids.firstIndex(of: segment.speakerId) ?? 0, print: print)
      }
      let voices = VoiceGroups.voices(of: turns)
      guard Set(voices).count > 1 else { return [] }
      return zip(turns, voices).map { turn, voice in
        SpeakerTurn(
          startMilliseconds: turn.startMilliseconds, endMilliseconds: turn.endMilliseconds,
          speaker: voice)
      }
    }

    private static func models() throws -> OfflineDiarizerModels {
      let resources = Bundle.module.resourceURL ?? Bundle.module.bundleURL
      let models = resources.appending(path: "Models", directoryHint: .isDirectory)
      func model(_ name: String, on units: MLComputeUnits) throws -> MLModel {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        return try MLModel(
          contentsOf: models.appending(path: "\(name).mlmodelc"), configuration: configuration)
      }
      // Notes are often made in the background, where iOS refuses GPU work.
      return OfflineDiarizerModels(
        segmentationModel: try model("Segmentation", on: .cpuAndNeuralEngine),
        fbankModel: try model("FBank", on: .cpuOnly),
        embeddingModel: try model("Embedding", on: .cpuAndNeuralEngine),
        pldaRhoModel: try model("PldaRho", on: .cpuAndNeuralEngine),
        pldaPsi: try PLDAParameters.psi(
          from: Data(contentsOf: models.appending(path: "plda-parameters.json"))),
        compilationDuration: 0)
    }
  }

  /// Runs what it is given in the order it came, each after the last ended.
  private actor OneAtATime {
    private var last: Task<Void, Never>?

    func run<Value: Sendable>(
      _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
      let previous = last
      let task = Task {
        await previous?.value
        try Task.checkCancellation()
        return try await work()
      }
      last = Task { _ = await task.result }
      return try await withTaskCancellationHandler {
        try await task.value
      } onCancel: {
        task.cancel()
      }
    }
  }

  /// The one tensor of `plda-parameters.json` the diarizer needs: little-endian
  /// 32-bit floats in base64.
  private struct PLDAParameters: Decodable {
    struct Tensor: Decodable {
      let data: Data
      enum CodingKeys: String, CodingKey { case data = "data_base64" }
    }
    let tensors: [String: Tensor]

    static func psi(from json: Data) throws -> [Double] {
      let bytes = try JSONDecoder().decode(PLDAParameters.self, from: json).tensors["psi"]?.data
      guard let bytes, !bytes.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
      return stride(from: 0, to: bytes.count - 3, by: 4).map { offset in
        let bits = (0..<4).reduce(UInt32(0)) {
          $0 | UInt32(bytes[bytes.startIndex + offset + $1]) << (8 * $1)
        }
        return Double(Float(bitPattern: bits))
      }
    }
  }
#endif
