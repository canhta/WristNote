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
///
/// A Recording survives breaks. Pausing and an interruption (a call, Siri)
/// each close the open Chunk and carry on in the same Recording when resumed;
/// the time between does not count towards Mark times or Chunk offsets. An
/// interruption not resumed within `interruptionTimeout` ends the Recording as
/// partial; a critically low battery ends it at once. Every closed Chunk and
/// the Recording's journal are saved in the `ChunkStore`, and the open Chunk
/// is written as PCM that stays readable, so after the app is killed
/// `recoverStoredRecordings()` turns the open Chunk's audio into the
/// Recording's partial final Chunk and resends every Chunk the iPhone has not
/// acknowledged.
public actor Recorder {
  public enum Phase: Equatable, Sendable {
    case idle
    case recording(noteID: UUID)
    /// Stopped, but Undo is still possible.
    case stopping(noteID: UUID)
    /// The Wearer paused. The audio session stays active, the audio is dropped.
    case paused(noteID: UUID)
    /// The microphone was taken away. The Wearer must resume by hand.
    case interrupted(noteID: UUID)
  }

  public enum RecorderError: Error {
    case alreadyRecording
  }

  private struct OpenChunk {
    let sequence: Int
    let startFrame: Int
    /// The PCM file the audio is written to until the Chunk closes.
    let openFileURL: URL
    let writer: OpenChunkFile
    var frameCount = 0
    var marks: [Int] = []
  }

  private struct Session {
    let noteID: UUID
    let mode: Mode
    let noticeGiven: Bool
    let startedAt: Date
    /// Nil while paused or interrupted.
    var chunk: OpenChunk?
    /// The sequence the next opened Chunk gets.
    var nextSequence = 0
    /// Frames recorded in closed Chunks.
    var closedFrames = 0
    var heldBack: [Float] = []

    var recordedFrames: Int {
      chunk.map { $0.startFrame + $0.frameCount } ?? closedFrames
    }
  }

  /// A moment fixed in advance: something to wait for it, and a way to ask
  /// whether it has passed, for when the app was suspended past it.
  private struct Deadline: Sendable {
    let wait: @Sendable () async throws -> Void
    let hasPassed: @Sendable () -> Bool
  }

  public private(set) var phase: Phase = .idle

  private let source: any AudioSource
  private let transport: any ChunkTransport
  private let store: ChunkStore
  private let alerts: (any RecordingAlerts)?
  private let startSound: (any StartSound)?
  private let playsStartSound: @Sendable () -> Bool
  private let format: ChunkFormat
  private let startDeadline: @Sendable (Duration) -> Deadline
  private let undoWindow: Duration
  private let interruptionTimeout: Duration
  private let framesPerChunk: Int
  private let now: @Sendable () -> Date
  private var session: Session?
  private var isStarting = false
  private var undoTimer: Task<Void, Never>?
  private var interruptionTimer: Task<Void, Never>?
  private var interruptionDeadline: Deadline?
  private let logger = Logger(category: "Recorder")

  public init<C: Clock<Duration>>(
    source: any AudioSource,
    transport: any ChunkTransport,
    store: ChunkStore,
    alerts: (any RecordingAlerts)? = nil,
    startSound: (any StartSound)? = nil,
    playsStartSound: @escaping @Sendable () -> Bool = { true },
    format: ChunkFormat = .standard,
    clock: C = ContinuousClock(),
    undoWindow: Duration = .seconds(3),
    interruptionTimeout: Duration = .seconds(15 * 60),
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.source = source
    self.transport = transport
    self.store = store
    self.alerts = alerts
    self.startSound = startSound
    self.playsStartSound = playsStartSound
    self.format = format
    startDeadline = { window in
      let deadline = clock.now.advanced(by: window)
      return Deadline(
        wait: { try await clock.sleep(until: deadline, tolerance: nil) },
        hasPassed: { clock.now >= deadline })
    }
    self.undoWindow = undoWindow
    self.interruptionTimeout = interruptionTimeout
    self.now = now
    framesPerChunk = Int(format.sampleRate) * format.durationMilliseconds / 1_000
  }

  /// Starts a new Recording and returns the ID of the Note it becomes. A
  /// Recording in a Mode that gives notice plays the start sound first, when
  /// the Wearer has not turned it off; the Recording carries whether it did.
  public func start(mode: Mode = .auto) async throws -> UUID {
    guard phase == .idle, !isStarting else { throw RecorderError.alreadyRecording }
    isStarting = true
    defer { isStarting = false }
    let noticeGiven = await giveStartNotice(for: mode)
    let noteID = UUID()
    var new = Session(
      noteID: noteID, mode: mode, noticeGiven: noticeGiven, startedAt: now())
    new.chunk = try openChunk(in: &new)
    session = new
    phase = .recording(noteID: noteID)
    do {
      try store.save(
        RecordingJournal(
          noteID: noteID, mode: mode, noticeGiven: noticeGiven, startedAt: new.startedAt))
      try await source.start(format: format) { [weak self] frames in
        await self?.receive(frames)
      }
    } catch {
      session?.chunk?.writer.close()
      do {
        try store.discard(noteID: noteID)
      } catch {
        logger.error(
          "Recording \(noteID, privacy: .public) that never began was not removed: \(error)")
      }
      session = nil
      phase = .idle
      throw error
    }
    logger.info("Recording \(noteID, privacy: .public) started")
    return noteID
  }

  /// Plays the start sound if this Recording should and can. A sound that
  /// fails never stops the Recording; it just means no notice was given.
  private func giveStartNotice(for mode: Mode) async -> Bool {
    guard mode.givesStartNotice, let startSound, playsStartSound() else { return false }
    do {
      try await startSound.play()
      return true
    } catch {
      logger.error("Start sound did not play: \(error)")
      return false
    }
  }

  /// Stops the Recording, leaving `undoWindow` for `undo()`. A paused or
  /// interrupted Recording has no audio to take back, so it ends at once.
  public func stop() async {
    switch phase {
    case .recording(let noteID):
      phase = .stopping(noteID: noteID)
      let deadline = startDeadline(undoWindow)
      undoTimer = Task {
        do {
          try await deadline.wait()
        } catch {
          return
        }
        await self.undoWindowElapsed(noteID: noteID)
      }
    case .paused, .interrupted:
      await finish(isPartial: false, alert: nil)
    case .idle, .stopping:
      return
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

  /// Pauses the Recording. The open Chunk is closed and sent, so a pause
  /// never leaves audio only in a file that is still being written.
  public func pause() {
    guard case .recording(let noteID) = phase, var current = session else { return }
    closeOpenChunk(in: &current, isFinal: false, isPartial: false)
    session = current
    phase = .paused(noteID: noteID)
  }

  /// Carries on after a pause or an interruption, in the same Recording.
  /// Returns false when there is nothing to resume, or when an interruption
  /// had already run out and the Recording ended as partial. Throws, staying
  /// interrupted, when the microphone cannot start again.
  @discardableResult
  public func resume() async throws -> Bool {
    switch phase {
    case .paused(let noteID):
      guard var current = session else { return false }
      current.chunk = try openChunk(in: &current)
      session = current
      phase = .recording(noteID: noteID)
      return true
    case .interrupted(let noteID):
      guard var current = session else { return false }
      if interruptionDeadline?.hasPassed() == true {
        await finish(isPartial: true, alert: .endedPartial(noteID: noteID))
        return false
      }
      current.chunk = try openChunk(in: &current)
      session = current
      phase = .recording(noteID: noteID)
      do {
        try await source.start(format: format) { [weak self] frames in
          await self?.receive(frames)
        }
      } catch {
        if var failed = session, let chunk = failed.chunk {
          chunk.writer.close()
          discardUnusedFile(chunk.openFileURL)
          failed.chunk = nil
          failed.nextSequence -= 1
          session = failed
        }
        phase = .interrupted(noteID: noteID)
        throw error
      }
      interruptionTimer?.cancel()
      interruptionTimer = nil
      interruptionDeadline = nil
      alerts?.raise(.resumed(noteID: noteID))
      return true
    default:
      return false
    }
  }

  /// The microphone was taken away, by a call or Siri. The open Chunk is
  /// closed and sent, the Wearer is alerted, and the Recording waits to be
  /// resumed for `interruptionTimeout`.
  public func interrupt() async {
    switch phase {
    case .recording(let noteID), .paused(let noteID):
      guard var current = session else { return }
      if current.chunk != nil {
        closeOpenChunk(in: &current, isFinal: false, isPartial: false)
      }
      session = current
      phase = .interrupted(noteID: noteID)
      await source.stop()
      guard phase == .interrupted(noteID: noteID) else { return }
      let deadline = startDeadline(interruptionTimeout)
      interruptionDeadline = deadline
      interruptionTimer = Task {
        do {
          try await deadline.wait()
        } catch {
          return
        }
        await self.interruptionTimedOut(noteID: noteID)
      }
      alerts?.raise(.interrupted(noteID: noteID))
      logger.info("Recording \(noteID, privacy: .public) interrupted")
    case .stopping:
      await finish(isPartial: false, alert: nil)
    case .idle, .interrupted:
      return
    }
  }

  /// The Watch battery is critically low: the Recording ends at once with
  /// everything captured so far.
  public func criticalBatteryReached() async {
    switch phase {
    case .recording(let noteID), .paused(let noteID), .interrupted(let noteID):
      await finish(isPartial: false, alert: .endedOnLowBattery(noteID: noteID))
    case .stopping:
      await finish(isPartial: false, alert: nil)
    case .idle:
      return
    }
  }

  /// Flags the current moment of the Recording. Returns its time in
  /// milliseconds from the start of the Recording, or nil when no audio is
  /// being recorded.
  @discardableResult
  public func mark() -> Int? {
    guard case .recording = phase, var current = session, var chunk = current.chunk else {
      return nil
    }
    let time = milliseconds(frames: chunk.startFrame + chunk.frameCount)
    chunk.marks.append(time)
    current.chunk = chunk
    session = current
    do {
      try store.save(
        RecordingJournal(
          noteID: current.noteID, mode: current.mode, noticeGiven: current.noticeGiven,
          startedAt: current.startedAt, nextSequence: chunk.sequence,
          endMilliseconds: milliseconds(frames: chunk.startFrame),
          openChunkMarks: chunk.marks))
    } catch {
      logger.error("Recording \(current.noteID, privacy: .public) did not save a Mark: \(error)")
    }
    return time
  }

  /// After a relaunch: ends every Recording the app's death left open, as
  /// partial, with the audio of the Chunk it was recording as its final
  /// Chunk, then sends every Chunk the iPhone has not acknowledged. The
  /// iPhone stores a Chunk it already has once, so resending is safe. Call it
  /// before the transport's session is activated.
  public func recoverStoredRecordings() throws {
    guard phase == .idle else { return }
    for journal in try store.journals() where !journal.isFinished {
      if recoverOpenChunk(of: journal) {
        logger.info("Recording \(journal.noteID, privacy: .public) ended partial after a relaunch")
        continue
      }
      emptyFinalChunk(
        noteID: journal.noteID, mode: journal.mode, noticeGiven: journal.noticeGiven,
        startedAt: journal.startedAt,
        sequence: journal.nextSequence, startMilliseconds: journal.endMilliseconds,
        isPartial: true)
      logger.info("Recording \(journal.noteID, privacy: .public) ended partial after a relaunch")
    }
    for chunk in try store.unacknowledgedChunks(logger: logger) {
      transport.send(chunk)
    }
  }

  /// Encodes the audio the killed app left in its open Chunk into the
  /// Recording's partial final Chunk. Returns false when there was no audio
  /// to keep, so the Recording ends with an empty final Chunk instead.
  private func recoverOpenChunk(of journal: RecordingJournal) -> Bool {
    let key = ChunkKey(noteID: journal.noteID, sequence: journal.nextSequence)
    let open = store.openFileURL(for: key)
    guard FileManager.default.fileExists(atPath: open.path(percentEncoded: false)) else {
      return false
    }
    let audio = store.fileURL(for: key)
    let frames: Int
    do {
      frames = try ChunkEncoding.encode(open, to: audio, format: format)
    } catch {
      logger.fault(
        "Chunk \(key.noteID, privacy: .public)/\(key.sequence) could not be recovered: \(error)")
      return false
    }
    guard frames > 0 else {
      discardUnusedFile(open)
      return false
    }
    let duration = milliseconds(frames: frames)
    recordClosed(
      ChunkMetadata(
        noteID: journal.noteID, sequence: key.sequence,
        startMilliseconds: journal.endMilliseconds, durationMilliseconds: duration,
        isFinal: true, mode: journal.mode, marks: journal.openChunkMarks, isPartial: true,
        noticeGiven: journal.noticeGiven, startedAt: journal.startedAt),
      audio: audio, endMilliseconds: journal.endMilliseconds + duration)
    discardUnusedFile(open)
    return true
  }

  private func interruptionTimedOut(noteID: UUID) async {
    guard phase == .interrupted(noteID: noteID) else { return }
    await finish(isPartial: true, alert: .endedPartial(noteID: noteID))
  }

  private func undoWindowElapsed(noteID: UUID) async {
    guard phase == .stopping(noteID: noteID) else { return }
    await finish(isPartial: false, alert: nil)
  }

  /// Closes the Recording: the open Chunk, or an empty one when a pause or
  /// interruption left none open, becomes the final Chunk.
  private func finish(isPartial: Bool, alert: RecordingAlert?) async {
    guard var current = session else { return }
    undoTimer?.cancel()
    undoTimer = nil
    interruptionTimer?.cancel()
    interruptionTimer = nil
    interruptionDeadline = nil
    session = nil
    phase = .idle
    if current.chunk != nil {
      closeOpenChunk(in: &current, isFinal: true, isPartial: isPartial)
    } else {
      sealEmptyFinalChunk(in: &current, isPartial: isPartial)
    }
    await source.stop()
    logger.info("Recording \(current.noteID, privacy: .public) finished")
    if let alert { alerts?.raise(alert) }
  }

  private func receive(_ frames: AudioFrames) {
    switch phase {
    case .idle, .paused, .interrupted:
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
    guard var current = session, current.chunk != nil else { return }
    var remaining = samples
    while !remaining.isEmpty {
      if current.chunk?.frameCount == framesPerChunk {
        closeOpenChunk(in: &current, isFinal: false, isPartial: false)
        do {
          current.chunk = try openChunk(in: &current)
        } catch {
          logger.fault(
            "Recording \(current.noteID, privacy: .public) could not open Chunk \(current.nextSequence): \(error)"
          )
          session = current
          return
        }
      }
      guard var chunk = current.chunk else { break }
      let count = min(framesPerChunk - chunk.frameCount, remaining.count)
      let slice = remaining.prefix(count)
      remaining = remaining.dropFirst(count)
      do {
        try chunk.writer.write(slice)
        chunk.frameCount += count
        current.chunk = chunk
      } catch {
        logger.fault(
          "Recording \(current.noteID, privacy: .public) dropped \(count) frames: \(error)")
      }
    }
    session = current
  }

  private func openChunk(in session: inout Session) throws -> OpenChunk {
    let sequence = session.nextSequence
    let url = try store.prepareOpenFile(
      for: ChunkKey(noteID: session.noteID, sequence: sequence))
    let chunk = OpenChunk(
      sequence: sequence, startFrame: session.closedFrames, openFileURL: url,
      writer: try OpenChunkFile(url: url, format: format))
    session.nextSequence += 1
    return chunk
  }

  /// Closes the open Chunk, encodes it, saves it and the journal, and hands
  /// it to the transport. The PCM file goes only once the encoded Chunk is
  /// in the journal; if encoding fails it stays, and nothing is sent.
  private func closeOpenChunk(in session: inout Session, isFinal: Bool, isPartial: Bool) {
    guard let chunk = session.chunk else { return }
    chunk.writer.close()
    session.chunk = nil
    session.closedFrames = chunk.startFrame + chunk.frameCount
    let start = milliseconds(frames: chunk.startFrame)
    let end = milliseconds(frames: session.closedFrames)
    let audio = store.fileURL(for: ChunkKey(noteID: session.noteID, sequence: chunk.sequence))
    do {
      _ = try ChunkEncoding.encode(chunk.openFileURL, to: audio, format: format)
    } catch {
      let noteID = session.noteID
      logger.fault(
        "Chunk \(noteID, privacy: .public)/\(chunk.sequence) could not be encoded: \(error)")
      return
    }
    defer { discardUnusedFile(chunk.openFileURL) }
    transport.send(
      recordClosed(
        ChunkMetadata(
          noteID: session.noteID, sequence: chunk.sequence, startMilliseconds: start,
          durationMilliseconds: end - start, isFinal: isFinal, mode: session.mode,
          marks: chunk.marks, isPartial: isPartial, noticeGiven: session.noticeGiven,
          startedAt: session.startedAt),
        audio: audio, endMilliseconds: end))
  }

  /// Ends a Recording that has no open Chunk with a Chunk of no audio, which
  /// only carries the final and partial flags.
  private func sealEmptyFinalChunk(in session: inout Session, isPartial: Bool) {
    let sequence = session.nextSequence
    let start = milliseconds(frames: session.closedFrames)
    session.nextSequence += 1
    if let chunk = emptyFinalChunk(
      noteID: session.noteID, mode: session.mode, noticeGiven: session.noticeGiven,
      startedAt: session.startedAt,
      sequence: sequence, startMilliseconds: start, isPartial: isPartial)
    {
      transport.send(chunk)
    }
  }

  @discardableResult
  private func emptyFinalChunk(
    noteID: UUID, mode: Mode, noticeGiven: Bool, startedAt: Date, sequence: Int,
    startMilliseconds: Int,
    isPartial: Bool
  ) -> Chunk? {
    do {
      let url = try store.prepareFile(for: ChunkKey(noteID: noteID, sequence: sequence))
      try ChunkEncoding.writeEmpty(to: url, format: format)
      return recordClosed(
        ChunkMetadata(
          noteID: noteID, sequence: sequence, startMilliseconds: startMilliseconds,
          durationMilliseconds: 0, isFinal: true, mode: mode, isPartial: isPartial,
          noticeGiven: noticeGiven, startedAt: startedAt),
        audio: url, endMilliseconds: startMilliseconds)
    } catch {
      logger.fault(
        "Recording \(noteID, privacy: .public) could not write its final Chunk: \(error)")
      return nil
    }
  }

  /// Saves a closed Chunk's metadata and the Recording's journal, so a
  /// relaunch can resend it, and returns the Chunk for the transport.
  private func recordClosed(_ metadata: ChunkMetadata, audio: URL, endMilliseconds: Int) -> Chunk {
    do {
      try store.record(
        closed: metadata,
        journal: RecordingJournal(
          noteID: metadata.noteID, mode: metadata.mode, noticeGiven: metadata.noticeGiven,
          startedAt: metadata.startedAt,
          nextSequence: metadata.sequence + 1,
          endMilliseconds: endMilliseconds, isFinished: metadata.isFinal))
    } catch {
      logger.fault(
        "Chunk \(metadata.noteID, privacy: .public)/\(metadata.sequence) was not recorded in the journal: \(error)"
      )
    }
    return Chunk(metadata: metadata, file: audio)
  }

  /// Removes an open Chunk's PCM file once it has been encoded, or the empty
  /// first one of a Recording that never started.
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
