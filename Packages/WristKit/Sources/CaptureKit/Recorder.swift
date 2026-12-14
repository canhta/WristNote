import Foundation
import NoteKit
import TransferKit
import os

/// Records one Recording at a time into gap-free Chunks.
///
/// Audio is split on exact sample counts, so each Chunk starts on the sample
/// after the previous one ends. Stopping opens an Undo window: the audio
/// session stays active and captured audio is held back; Undo keeps it and
/// carries on in the same Recording, while letting the window run out drops
/// it, closes the final Chunk and stops the source.
public actor Recorder {
  public enum Phase: Equatable, Sendable {
    case idle
    case recording(noteID: UUID)
    /// Stopped, but Undo is still possible.
    case stopping(noteID: UUID)
  }

  public enum RecorderError: Error {
    case alreadyRecording
  }

  private struct OpenChunk {
    let sequence: Int
    let startFrame: Int
    let fileURL: URL
    let writer: ChunkFileWriter
    var frameCount = 0
  }

  private struct Session {
    let noteID: UUID
    let mode: Mode
    var chunk: OpenChunk
    var heldBack: [Float] = []
  }

  public private(set) var phase: Phase = .idle

  private let source: any AudioSource
  private let transport: any ChunkTransport
  private let store: ChunkStore
  private let format: ChunkFormat
  /// Fixes a deadline `window` from now and returns a wait for it.
  private let startWaiting: @Sendable (Duration) -> @Sendable () async throws -> Void
  private let undoWindow: Duration
  private let framesPerChunk: Int
  private var session: Session?
  private var undoTimer: Task<Void, Never>?
  private let logger = Logger(subsystem: "com.canhta.wristnote", category: "Recorder")

  public init<C: Clock<Duration>>(
    source: any AudioSource,
    transport: any ChunkTransport,
    store: ChunkStore,
    format: ChunkFormat = .standard,
    clock: C = ContinuousClock(),
    undoWindow: Duration = .seconds(3)
  ) {
    self.source = source
    self.transport = transport
    self.store = store
    self.format = format
    startWaiting = { window in
      let deadline = clock.now.advanced(by: window)
      return { try await clock.sleep(until: deadline, tolerance: nil) }
    }
    self.undoWindow = undoWindow
    framesPerChunk = Int(format.sampleRate) * format.durationMilliseconds / 1_000
  }

  /// Starts a new Recording and returns the ID of the Note it becomes.
  public func start(mode: Mode = .auto) async throws -> UUID {
    guard phase == .idle else { throw RecorderError.alreadyRecording }
    let noteID = UUID()
    session = Session(
      noteID: noteID, mode: mode,
      chunk: try openChunk(noteID: noteID, sequence: 0, startFrame: 0))
    phase = .recording(noteID: noteID)
    do {
      try await source.start(format: format) { [weak self] frames in
        await self?.receive(frames)
      }
    } catch {
      if let chunk = session?.chunk {
        chunk.writer.close()
        discardUnusedFile(chunk.fileURL)
      }
      session = nil
      phase = .idle
      throw error
    }
    logger.info("Recording \(noteID, privacy: .public) started")
    return noteID
  }

  /// Stops the Recording, leaving `undoWindow` for `undo()`.
  public func stop() {
    guard case .recording(let noteID) = phase else { return }
    phase = .stopping(noteID: noteID)
    let waitForDeadline = startWaiting(undoWindow)
    undoTimer = Task {
      do {
        try await waitForDeadline()
      } catch {
        return
      }
      await self.undoWindowElapsed(noteID: noteID)
    }
  }

  /// Resumes the stopped Recording if the Undo window is still open.
  /// Audio captured since the stop is kept, so the Recording has no gap.
  @discardableResult
  public func undo() -> Bool {
    guard case .stopping(let noteID) = phase, var current = session else { return false }
    undoTimer?.cancel()
    undoTimer = nil
    phase = .recording(noteID: noteID)
    let heldBack = current.heldBack
    current.heldBack = []
    session = current
    append(heldBack[...])
    return true
  }

  private func undoWindowElapsed(noteID: UUID) async {
    guard phase == .stopping(noteID: noteID), let current = session else { return }
    undoTimer = nil
    session = nil
    phase = .idle
    finish(current.chunk, of: current, isFinal: true)
    await source.stop()
    logger.info("Recording \(noteID, privacy: .public) finished")
  }

  private func receive(_ frames: AudioFrames) {
    switch phase {
    case .idle:
      return
    case .stopping:
      session?.heldBack.append(contentsOf: frames.samples)
    case .recording:
      append(frames.samples[...])
    }
  }

  /// Writes samples into the open Chunk, rotating at exact Chunk boundaries.
  /// A full Chunk is closed only when more audio arrives, so the final Chunk
  /// is never empty unless the whole Recording is.
  private func append(_ samples: ArraySlice<Float>) {
    guard var current = session else { return }
    var remaining = samples
    while !remaining.isEmpty {
      if current.chunk.frameCount == framesPerChunk {
        let sequence = current.chunk.sequence + 1
        let startFrame = current.chunk.startFrame + current.chunk.frameCount
        finish(current.chunk, of: current, isFinal: false)
        do {
          current.chunk = try openChunk(
            noteID: current.noteID, sequence: sequence, startFrame: startFrame)
        } catch {
          logger.fault(
            "Recording \(current.noteID, privacy: .public) could not open Chunk \(sequence): \(error)"
          )
          session = current
          return
        }
      }
      let count = min(framesPerChunk - current.chunk.frameCount, remaining.count)
      let slice = remaining.prefix(count)
      remaining = remaining.dropFirst(count)
      do {
        try current.chunk.writer.write(slice)
        current.chunk.frameCount += count
      } catch {
        logger.fault(
          "Recording \(current.noteID, privacy: .public) dropped \(count) frames: \(error)")
      }
    }
    session = current
  }

  private func openChunk(noteID: UUID, sequence: Int, startFrame: Int) throws -> OpenChunk {
    let url = try store.prepareFile(for: ChunkKey(noteID: noteID, sequence: sequence))
    return OpenChunk(
      sequence: sequence, startFrame: startFrame, fileURL: url,
      writer: try ChunkFileWriter(url: url, format: format))
  }

  private func finish(_ chunk: OpenChunk, of session: Session, isFinal: Bool) {
    chunk.writer.close()
    let start = milliseconds(frames: chunk.startFrame)
    let end = milliseconds(frames: chunk.startFrame + chunk.frameCount)
    transport.send(
      Chunk(
        metadata: ChunkMetadata(
          noteID: session.noteID,
          sequence: chunk.sequence,
          startMilliseconds: start,
          durationMilliseconds: end - start,
          isFinal: isFinal,
          mode: session.mode
        ),
        file: chunk.fileURL
      ))
  }

  /// Removes the empty first Chunk of a Recording that never started.
  private func discardUnusedFile(_ url: URL) {
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      logger.error("Unused Chunk file was not removed: \(error)")
    }
  }

  private func milliseconds(frames: Int) -> Int {
    Int((Double(frames) * 1_000 / format.sampleRate).rounded(.down))
  }
}
