import AVFoundation
import Foundation
import NoteKit
import TransferKit
import os

/// Turns an audio file the Wearer already has (Voice Memos, a call app, a
/// file someone sent) into one Recording: Mode Auto, cut into Chunks by the
/// same Recorder that records the microphone, and handed to the pipeline by
/// `transport`. The file is only read: the Recording's Chunks and the audio
/// reassembled from them are the copy that audio retention applies to.
public enum AudioFileImport {
  public enum ImportError: Error, Equatable {
    /// Not audio this iPhone can decode.
    case unreadable
    /// Audio with no sound in it: zero frames.
    case empty
    /// The import's task was cancelled, at whatever point. Nothing is kept
    /// here; the Chunks the pipeline already took belong to `noteID`, for
    /// the caller to delete.
    case cancelled(noteID: UUID)
  }

  /// How far an import has read its file.
  public struct Progress: Equatable, Sendable {
    public let read: Duration
    public let total: Duration

    public var fraction: Double {
      total > .zero ? min(read / total, 1) : 0
    }
  }

  /// Records `file` into a new Recording and returns the ID of the Note it
  /// becomes, named by the file until it is written, once every Chunk is
  /// closed. Throws `ImportError` before any
  /// Recording exists when the file cannot become one, and `cancelled` when
  /// the task is cancelled while it reads.
  public static func record(
    _ file: URL, recordedAt: Date?, transport: any ChunkTransport, store: ChunkStore,
    progress: @escaping @Sendable (Progress) -> Void = { _ in }
  ) async throws -> UUID {
    let source = try FileAudioSource(file: file, progress: progress)
    let recorder = Recorder(
      source: source, recordedOn: .imported, transport: transport, store: store,
      undoWindow: .zero)
    let noteID = try await recorder.start(
      mode: .auto, startedAt: recordedAt, fileName: file.deletingPathExtension().lastPathComponent)
    await withTaskCancellationHandler {
      await source.delivered()
    } onCancel: {
      Task { await source.stop() }
    }
    if Task.isCancelled {
      await recorder.discard()
      throw ImportError.cancelled(noteID: noteID)
    }
    await recorder.finish()
    // A cancel that lands while the last Chunk closes still cancels: the
    // whole Recording is with the pipeline, for the caller to delete.
    if Task.isCancelled { throw ImportError.cancelled(noteID: noteID) }
    return noteID
  }

  /// When the audio was recorded, as far as the file tells: the creation date
  /// in its metadata, else the file's own creation date.
  public static func recordedAt(_ file: URL) async -> Date? {
    if let item = try? await AVURLAsset(url: file).load(.creationDate) {
      if let date = try? await item.load(.dateValue) { return date }
    }
    return try? file.resourceValues(forKeys: [.creationDateKey]).creationDate
  }
}

/// An audio file as an `AudioSource`: read a second at a time, mixed down to
/// mono and resampled to the Chunk format, so a two-hour file never sits in
/// memory. Each buffer is delivered only once the Recorder has taken the one
/// before.
actor FileAudioSource: AudioSource {
  private let file: AVAudioFile
  private var pump: Task<Void, Never>?
  private var isDelivered = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private let progress: @Sendable (AudioFileImport.Progress) -> Void
  private let logger = Logger(category: "FileAudioSource")

  init(file url: URL, progress: @escaping @Sendable (AudioFileImport.Progress) -> Void) throws {
    self.progress = progress
    do {
      file = try AVAudioFile(forReading: url)
    } catch {
      throw AudioFileImport.ImportError.unreadable
    }
    guard file.length > 0 else { throw AudioFileImport.ImportError.empty }
  }

  func start(
    format: ChunkFormat,
    deliver: @escaping @Sendable (AudioFrames) async -> Void
  ) async throws {
    guard
      let output = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate,
        channels: AVAudioChannelCount(format.channelCount), interleaved: false),
      let converter = AVAudioConverter(from: file.processingFormat, to: output)
    else { throw AudioFileImport.ImportError.unreadable }
    converter.downmix = true
    pump = Task { await self.read(converter: converter, output: output, deliver: deliver) }
  }

  func stop() async {
    pump?.cancel()
    pump = nil
  }

  /// Returns once the whole file has been delivered, or reading it stopped.
  func delivered() async {
    if isDelivered { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  private func read(
    converter: AVAudioConverter, output: AVAudioFormat,
    deliver: @Sendable (AudioFrames) async -> Void
  ) async {
    defer { finishDelivery() }
    let inputFrames: AVAudioFrameCount = AVAudioFrameCount(file.processingFormat.sampleRate)
    guard
      let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: inputFrames),
      let target = AVAudioPCMBuffer(
        pcmFormat: output, frameCapacity: AVAudioFrameCount(output.sampleRate))
    else { return }
    let file = file
    let rate = file.processingFormat.sampleRate
    let total = Duration.seconds(Double(file.length) / rate)
    while !Task.isCancelled {
      var readError: (any Error)?
      var conversionError: NSError?
      let status = converter.convert(to: target, error: &conversionError) { _, inputStatus in
        do {
          try file.read(into: input, frameCount: inputFrames)
        } catch {
          readError = error
        }
        guard readError == nil, input.frameLength > 0 else {
          inputStatus.pointee = .endOfStream
          return nil
        }
        inputStatus.pointee = .haveData
        return input
      }
      if let error = readError ?? conversionError {
        logger.error("Imported file stopped reading: \(error)")
      }
      if target.frameLength > 0, let channel = target.floatChannelData?[0] {
        await deliver(
          AudioFrames(
            samples: Array(UnsafeBufferPointer(start: channel, count: Int(target.frameLength)))))
      }
      progress(
        AudioFileImport.Progress(
          read: .seconds(Double(file.framePosition) / rate), total: total))
      if status == .endOfStream || status == .error { return }
    }
  }

  private func finishDelivery() {
    isDelivered = true
    for waiter in waiters { waiter.resume() }
    waiters = []
  }
}
