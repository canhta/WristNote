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
    /// The file cannot be opened now, whatever it holds.
    case notOpened
    /// The file stopped being readable part way: what was read is `noteID`,
    /// a partial Recording.
    case cutShort(noteID: UUID)
    /// There was no room for the audio. Nothing is kept here; as after a
    /// cancel, the Chunks the pipeline took belong to `noteID`.
    case notSaved(noteID: UUID)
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

  /// Records `file` into a Recording and returns the ID of the Note it
  /// becomes, named by the file until it is written, once every Chunk is
  /// closed. Throws `ImportError` before any Recording exists when the file
  /// cannot become one, `cutShort` when only its start could be read, and
  /// `cancelled` when the task is cancelled while it reads.
  ///
  /// `isOurCopy` says the file is the app's own, to be removed. It goes at
  /// the one safe moment, when the last Chunk is saved and not yet handed
  /// over: until then a relaunch reads on from the file into the same
  /// Recording, and from then on the store knows the file is done with.
  public static func record(
    _ file: URL, recordedAt: Date?, transport: any ChunkTransport, store: ChunkStore,
    isOurCopy: Bool = false, progress: @escaping @Sendable (Progress) -> Void = { _ in }
  ) async throws -> UUID {
    let sharedFile = isOurCopy ? fileNumber(file) : nil
    let unfinished = try sharedFile.flatMap { number in
      try store.journals().first { $0.sharedFile == number && !$0.isFinished }
    }
    let source = try FileAudioSource(
      file: file, skippingMilliseconds: unfinished?.endMilliseconds ?? 0, progress: progress)
    let recorder = Recorder(
      source: source, recordedOn: .imported,
      transport: isOurCopy ? RemovingTransport(file: file, transport: transport) : transport,
      store: store, alerts: StopsWhenNotSaving(source: source), undoWindow: .zero)
    let noteID =
      if let unfinished {
        try await recorder.resume(unfinished)
      } else {
        try await recorder.start(
          mode: .auto, startedAt: recordedAt,
          fileName: file.deletingPathExtension().lastPathComponent, sharedFile: sharedFile)
      }
    await withTaskCancellationHandler {
      await source.delivered()
    } onCancel: {
      Task { await source.stop() }
    }
    if Task.isCancelled {
      await recorder.discard()
      throw ImportError.cancelled(noteID: noteID)
    }
    if await recorder.isMissingAudio {
      await recorder.discard()
      throw ImportError.notSaved(noteID: noteID)
    }
    let isCutShort = await source.isCutShort
    if isCutShort, unfinished == nil, await !source.hasDelivered {
      await recorder.discard()
      throw ImportError.unreadable
    }
    await recorder.finish(isPartial: isCutShort)
    // A cancel that lands while the last Chunk closes still cancels: the
    // whole Recording is with the pipeline, for the caller to delete.
    if Task.isCancelled { throw ImportError.cancelled(noteID: noteID) }
    if isCutShort { throw ImportError.cutShort(noteID: noteID) }
    return noteID
  }

  /// What tells `file` from every other, even one that had its name before.
  static func fileNumber(_ file: URL) -> Int? {
    let attributes = try? FileManager.default.attributesOfItem(
      atPath: file.path(percentEncoded: false))
    return (attributes?[.systemFileNumber] as? NSNumber)?.intValue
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

/// Removes the app's copy of an imported file as its final Chunk leaves: the
/// Chunk and its journal are saved by then, and the journal goes only once
/// the Chunk is received.
private struct RemovingTransport: ChunkTransport {
  let file: URL
  let transport: any ChunkTransport

  func send(_ chunk: Chunk) {
    if chunk.metadata.isFinal { AudioImportQueue.removeIfThere(file) }
    transport.send(chunk)
  }
}

/// An import reads faster than time passes, so it stops at the first audio
/// that cannot be saved instead of dropping the rest.
private struct StopsWhenNotSaving: RecordingAlerts {
  let source: FileAudioSource

  func raise(_ alert: RecordingAlert) {
    guard case .notSaving = alert else { return }
    Task { await source.stop() }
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
  /// Reading failed before the end of the file.
  private(set) var isCutShort = false
  /// Any audio was delivered.
  private(set) var hasDelivered = false
  /// Audio an earlier import already has, read again and left out.
  private let skippedMilliseconds: Int
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private let progress: @Sendable (AudioFileImport.Progress) -> Void
  private let logger = Logger(category: "FileAudioSource")

  init(
    file url: URL, skippingMilliseconds: Int = 0,
    progress: @escaping @Sendable (AudioFileImport.Progress) -> Void
  ) throws {
    self.progress = progress
    skippedMilliseconds = skippingMilliseconds
    // Told apart from a file that is not audio, which never will be.
    do {
      try FileHandle(forReadingFrom: url).close()
    } catch {
      throw AudioFileImport.ImportError.notOpened
    }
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
    let skipped = format.frames(milliseconds: skippedMilliseconds)
    pump = Task {
      await self.read(converter: converter, output: output, skipping: skipped, deliver: deliver)
    }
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
    converter: AVAudioConverter, output: AVAudioFormat, skipping skipped: Int,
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
    var leftToSkip = skipped
    let rate = file.processingFormat.sampleRate
    let total = Duration.seconds(Double(file.length) / rate)
    while !Task.isCancelled {
      var readError: (any Error)?
      var conversionError: NSError?
      let status = converter.convert(to: target, error: &conversionError) { _, inputStatus in
        input.frameLength = 0
        do {
          // At its end a read throws too, so only a read before it can fail.
          if file.framePosition < file.length {
            try file.read(into: input, frameCount: inputFrames)
          }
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
        isCutShort = true
      }
      if target.frameLength > 0, let channel = target.floatChannelData?[0] {
        let samples = UnsafeBufferPointer(start: channel, count: Int(target.frameLength))
        let kept = Array(samples.dropFirst(leftToSkip))
        leftToSkip = max(leftToSkip - samples.count, 0)
        if !kept.isEmpty {
          hasDelivered = true
          await deliver(AudioFrames(samples: kept))
        }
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
