import AVFoundation
import Foundation
import NoteKit

/// The iPhone's durable store of received Chunks, one folder per Recording.
/// Storing is idempotent on `ChunkKey`, so duplicates and out-of-order
/// deliveries are harmless.
public struct ChunkInbox: Sendable {
  /// What the inbox knows about one Recording's Chunks.
  public struct Progress: Hashable, Sendable {
    public let mode: Mode
    public let receivedSequences: [Int]
    /// The sequence of the final Chunk, once it has arrived.
    public let finalSequence: Int?
    /// When the Recording started on the Watch's clock.
    public let startedAt: Date
    /// Where the Recording was made.
    public let source: RecordingSource
    /// The imported file's name without its extension, if it was imported.
    public let fileName: String?

    /// True once the final Chunk and every Chunk before it have arrived.
    public var isComplete: Bool {
      guard let finalSequence else { return false }
      return receivedSequences == Array(0...finalSequence)
    }
  }

  public let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// Stores a copy of the Chunk. Returns false when it was already stored.
  @discardableResult
  public func store(_ chunk: Chunk) throws -> Bool {
    let folder = folder(for: chunk.metadata.recording.noteID)
    let metadataFile = folder.appending(path: "\(chunk.metadata.sequence).json")
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: metadataFile.path(percentEncoded: false)) {
      return false
    }
    try StoragePolicy.createProtectedDirectory(at: folder)
    let audioFile = audioFile(for: chunk.metadata.key)
    if fileManager.fileExists(atPath: audioFile.path(percentEncoded: false)) {
      try fileManager.removeItem(at: audioFile)
    }
    try fileManager.copyItem(at: chunk.file, to: audioFile)
    try StoragePolicy.protect(audioFile)
    // The metadata file is written last: its presence means the Chunk is stored.
    try JSONEncoder().encode(chunk.metadata).write(to: metadataFile, options: .atomic)
    try StoragePolicy.protect(metadataFile)
    return true
  }

  /// The Recordings that have at least one stored Chunk, readable or not: a
  /// folder that cannot be read is listed too, so its Recording fails alone
  /// when it is asked for.
  public func noteIDs() throws -> [UUID] {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
      return []
    }
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil
    )
    .compactMap { UUID(uuidString: $0.lastPathComponent) }
    .filter { noteID in
      guard let files = try? metadataFiles(noteID: noteID) else { return true }
      return !files.isEmpty
    }
  }

  public func progress(noteID: UUID) throws -> Progress? {
    let stored = try storedMetadata(noteID: noteID)
    guard let first = stored.first else { return nil }
    return Progress(
      mode: first.recording.mode,
      receivedSequences: stored.map(\.sequence),
      finalSequence: stored.first(where: \.isFinal)?.sequence,
      startedAt: stored.map(\.recording.startedAt).min() ?? first.recording.startedAt,
      source: first.recording.source,
      fileName: first.recording.fileName
    )
  }

  /// Joins the stored Chunks of a Recording, in sequence order, into one AAC
  /// file at `destination`. A sequence missing before the final Chunk (or with
  /// no final Chunk at all) makes the result partial.
  public func reassemble(noteID: UUID, to destination: URL) throws -> ReassembledRecording {
    let stored = try storedMetadata(noteID: noteID)
    guard let first = stored.first else { throw ReassemblyError.noChunks(noteID) }
    let lastSequence = stored.first(where: \.isFinal)?.sequence ?? stored.last?.sequence ?? 0
    let received = Set(stored.map(\.sequence))
    let missing = (0...lastSequence).filter { !received.contains($0) }
    let final = stored.first(where: \.isFinal)

    let folder = folder(for: noteID)
    let audioFiles = stored.map { folder.appending(path: "\($0.sequence).m4a") }
    let frames = try AudioJoiner.join(audioFiles, to: destination)
    return ReassembledRecording(
      noteID: noteID,
      mode: first.recording.mode,
      audio: destination,
      durationMilliseconds: frames.milliseconds,
      sequences: stored.map(\.sequence),
      missingSequences: missing,
      isIncomplete: !missing.isEmpty || final == nil,
      isPartial: !missing.isEmpty || final?.isPartial != false,
      marks: stored.flatMap(\.marks).sorted(),
      noticeGiven: first.recording.noticeGiven,
      startedAt: stored.map(\.recording.startedAt).min() ?? first.recording.startedAt
    )
  }

  /// Hands the stored Chunks with these sequences to another Note. Each is
  /// stored there before it leaves here, so a kill loses none, and doing it
  /// again stores none twice.
  public func move(_ sequences: [Int], ofNote noteID: UUID, to otherID: UUID) throws {
    let moved = Set(sequences)
    for metadata in try storedMetadata(noteID: noteID) where moved.contains(metadata.sequence) {
      let start = metadata.recording
      try store(
        Chunk(
          metadata: ChunkMetadata(
            recording: RecordingStart(
              noteID: otherID, mode: start.mode, noticeGiven: start.noticeGiven,
              startedAt: start.startedAt, source: start.source, fileName: start.fileName),
            sequence: metadata.sequence, startMilliseconds: metadata.startMilliseconds,
            durationMilliseconds: metadata.durationMilliseconds, isFinal: metadata.isFinal,
            marks: metadata.marks, isPartial: metadata.isPartial),
          file: audioFile(for: metadata.key)))
      try remove([metadata.sequence], ofNote: noteID)
    }
  }

  /// Removes every stored Chunk of a Recording, for a Note the Wearer deleted.
  public func remove(noteID: UUID) throws {
    let folder = folder(for: noteID)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
    try FileManager.default.removeItem(at: folder)
  }

  /// Removes the stored Chunks with these sequences, for a Note that holds
  /// them and whose audio is no longer kept, and the Recording's folder once
  /// it is empty. Any other Chunk stays, even one stored while this runs.
  public func remove(_ sequences: [Int], ofNote noteID: UUID) throws {
    let folder = folder(for: noteID)
    for sequence in sequences {
      // The metadata goes last: until then `store` takes the Chunk as stored
      // and writes nothing this could remove.
      for file in ["\(sequence).m4a", "\(sequence).json"].map({ folder.appending(path: $0) })
      where FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: file)
      }
    }
    // `rmdir` refuses a folder that holds anything; `removeItem` would not.
    guard rmdir(folder.path(percentEncoded: false)) != 0, ![ENOTEMPTY, ENOENT].contains(errno)
    else { return }
    throw CocoaError(.fileWriteUnknown)
  }

  /// Where the stored audio of a Chunk lives.
  public func audioFile(for key: ChunkKey) -> URL {
    folder(for: key.noteID).appending(path: "\(key.sequence).m4a")
  }

  private func folder(for noteID: UUID) -> URL {
    directory.appending(path: noteID.uuidString, directoryHint: .isDirectory)
  }

  private func storedMetadata(noteID: UUID) throws -> [ChunkMetadata] {
    let decoder = JSONDecoder()
    return try metadataFiles(noteID: noteID)
      .map { try decoder.decode(ChunkMetadata.self, from: Data(contentsOf: $0)) }
      .sorted { $0.sequence < $1.sequence }
  }

  private func metadataFiles(noteID: UUID) throws -> [URL] {
    let folder = folder(for: noteID)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return []
    }
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
  }
}

/// One Recording's audio joined from its Chunks.
public struct ReassembledRecording: Hashable, Sendable {
  public let noteID: UUID
  public let mode: Mode
  public let audio: URL
  public let durationMilliseconds: Int
  /// The sequences of the Chunks it was joined from.
  public let sequences: [Int]
  public let missingSequences: [Int]
  /// The final Chunk, or one before it, has not arrived.
  public let isIncomplete: Bool
  /// It is incomplete, or the Watch cut it short.
  public let isPartial: Bool
  /// The Wearer's Marks, in milliseconds from the start of the audio.
  public let marks: [Int]
  /// The Recording gave notice that it was recording.
  public let noticeGiven: Bool
  /// When the Recording started on the Watch's clock.
  public let startedAt: Date
}

public enum ReassemblyError: Error, Equatable {
  case noChunks(UUID)
  case unreadableAudio
}

/// Decodes Chunk audio and re-encodes it as one AAC file in the Chunk format.
enum AudioJoiner {
  struct Frames {
    let count: AVAudioFramePosition
    let sampleRate: Double

    var milliseconds: Int {
      sampleRate > 0 ? Int((Double(count) * 1000 / sampleRate).rounded()) : 0
    }
  }

  static func join(_ inputs: [URL], to destination: URL) throws -> Frames {
    guard let firstURL = inputs.first else { throw ReassemblyError.unreadableAudio }
    let first = try AVAudioFile(forReading: firstURL)
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
      try fileManager.removeItem(at: destination)
    }
    let output = try AVAudioFile(
      forWriting: destination,
      settings: first.fileFormat.settings,
      commonFormat: first.processingFormat.commonFormat,
      interleaved: first.processingFormat.isInterleaved
    )
    var total: AVAudioFramePosition = 0
    for url in inputs {
      let input = try AVAudioFile(forReading: url)
      if input.length == 0 { continue }
      let capacity = AVAudioFrameCount(max(input.length, 1))
      guard
        let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: capacity)
      else { throw ReassemblyError.unreadableAudio }
      try input.read(into: buffer)
      try output.write(from: buffer)
      total += AVAudioFramePosition(buffer.frameLength)
    }
    return Frames(count: total, sampleRate: first.processingFormat.sampleRate)
  }
}
