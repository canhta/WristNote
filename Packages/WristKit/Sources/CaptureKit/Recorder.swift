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
/// acknowledged. A closed Chunk's PCM file goes only once its encoded audio
/// is saved with the journal; a Chunk that cannot be encoded or saved keeps
/// its sequence and its PCM file, and is tried again at the next Chunk and
/// after a relaunch (ADR-0007).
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
  }

  private struct Session {
    /// What is saved about the Recording, kept current as it goes: the next
    /// Chunk's sequence (the open Chunk's, while one is open), the Marks in
    /// the open Chunk, and the closed Chunks still waiting to be sealed.
    var journal: RecordingJournal
    /// Nil while paused or interrupted.
    var chunk: OpenChunk?
    /// Frames recorded in closed Chunks.
    var closedFrames = 0
    var heldBack: [Float] = []

    var noteID: UUID { journal.recording.noteID }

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

  /// Leaving `.recording` (stop, pause, interruption or the end) drops the
  /// input level to silence, in the same step that changes the phase.
  public private(set) var phase: Phase = .idle {
    didSet {
      guard case .recording = oldValue else { return }
      if case .recording = phase { return }
      inputLevel?(0)
    }
  }

  private let source: any AudioSource
  /// Where this Recorder's Recordings are made, carried on every Chunk.
  private let recordedOn: RecordingSource
  private let transport: any ChunkTransport
  private let store: ChunkStore
  private let alerts: (any RecordingAlerts)?
  private let startSound: (any StartSound)?
  private let playsStartSound: @Sendable (Mode) -> Bool
  private let format: ChunkFormat
  private let startDeadline: @Sendable (Duration) -> Deadline
  private let undoWindow: Duration
  private let interruptionTimeout: Duration
  private let framesPerChunk: Int
  private let now: @Sendable () -> Date
  private let inputLevel: (@Sendable (Double) -> Void)?
  private var session: Session?
  private var isStarting = false
  private var undoTimer: Task<Void, Never>?
  private var interruptionTimer: Task<Void, Never>?
  private var interruptionDeadline: Deadline?
  private let logger = Logger(category: "Recorder")

  public init<C: Clock<Duration>>(
    source: any AudioSource,
    recordedOn: RecordingSource = .watch,
    transport: any ChunkTransport,
    store: ChunkStore,
    alerts: (any RecordingAlerts)? = nil,
    startSound: (any StartSound)? = nil,
    playsStartSound: @escaping @Sendable (Mode) -> Bool = { $0.givesStartNotice },
    format: ChunkFormat = .standard,
    clock: C = ContinuousClock(),
    undoWindow: Duration = .seconds(3),
    interruptionTimeout: Duration = .seconds(15 * 60),
    now: @escaping @Sendable () -> Date = { .now },
    inputLevel: (@Sendable (Double) -> Void)? = nil
  ) {
    self.source = source
    self.recordedOn = recordedOn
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
    self.inputLevel = inputLevel
    framesPerChunk = Int(format.sampleRate) * format.durationMilliseconds / 1_000
  }

  /// Starts a new Recording and returns the ID of the Note it becomes. A
  /// Recording in a Mode that gives notice plays the start sound first, when
  /// the Wearer has not turned it off; the Recording carries whether it did.
  /// `startedAt` overrides the clock, for an imported file made earlier, and
  /// `fileName` names that file (`RecordingStart.fileName`).
  public func start(mode: Mode = .auto, startedAt: Date? = nil, fileName: String? = nil)
    async throws -> UUID
  {
    guard phase == .idle, !isStarting else { throw RecorderError.alreadyRecording }
    isStarting = true
    defer { isStarting = false }
    let noticeGiven = await giveStartNotice(for: mode)
    let noteID = UUID()
    var new = Session(
      journal: RecordingJournal(
        recording: RecordingStart(
          noteID: noteID, mode: mode, noticeGiven: noticeGiven, startedAt: startedAt ?? now(),
          source: recordedOn, fileName: fileName)))
    new.chunk = try openChunk(in: new)
    session = new
    phase = .recording(noteID: noteID)
    do {
      try store.save(new.journal)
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
    logger.notice("Recording \(noteID, privacy: .public) started")
    return noteID
  }

  /// Plays the start sound if this Recording should and can. A sound that
  /// fails never stops the Recording; it just means no notice was given.
  private func giveStartNotice(for mode: Mode) async -> Bool {
    guard let startSound, playsStartSound(mode) else { return false }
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

  /// Ends the Recording at once, with no Undo window: for an imported file,
  /// which has nothing to take back.
  public func finish() async {
    guard phase != .idle else { return }
    await finish(isPartial: false, alert: nil)
  }

  /// Ends the Recording keeping nothing on this device: for an import the
  /// Wearer cancelled. Chunks already handed to the transport are the
  /// receiver's to drop. No final Chunk is sent, so the receiver never makes
  /// a Note of it.
  public func discard() async {
    guard let current = session else { return }
    undoTimer?.cancel()
    undoTimer = nil
    interruptionTimer?.cancel()
    interruptionTimer = nil
    interruptionDeadline = nil
    session = nil
    phase = .idle
    current.chunk?.writer.close()
    do {
      try store.discard(noteID: current.noteID)
    } catch {
      logger.error("Discarded Recording \(current.noteID, privacy: .public) left files: \(error)")
    }
    await source.stop()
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
      current.chunk = try openChunk(in: current)
      session = current
      phase = .recording(noteID: noteID)
      return true
    case .interrupted(let noteID):
      guard var current = session else { return false }
      if interruptionDeadline?.hasPassed() == true {
        await finish(isPartial: true, alert: .endedPartial(noteID: noteID))
        return false
      }
      current.chunk = try openChunk(in: current)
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
      // Alert before `source.stop()` suspends: a resume that slips in while
      // the microphone winds down must follow this alert, not precede it.
      alerts?.raise(.interrupted(noteID: noteID))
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
    guard case .recording = phase, var current = session, let chunk = current.chunk else {
      return nil
    }
    let time = milliseconds(frames: chunk.startFrame + chunk.frameCount)
    current.journal.openChunkMarks.append(time)
    session = current
    do {
      try store.save(current.journal)
    } catch {
      logger.error("Recording \(current.noteID, privacy: .public) did not save a Mark: \(error)")
    }
    return time
  }

  /// After a relaunch: ends every Recording the app's death left open, as
  /// partial, with the audio of the Chunk it was recording as its final
  /// Chunk, seals every closed Chunk whose audio is still only PCM, then
  /// sends every Chunk the iPhone has not acknowledged. The iPhone stores a
  /// Chunk it already has once, so resending is safe. Call it before the
  /// transport's session is activated.
  public func recoverStoredRecordings() throws {
    guard phase == .idle else { return }
    for var journal in try store.journals() {
      if !journal.isFinished {
        endOpenChunk(of: &journal)
        logger.notice(
          "Recording \(journal.recording.noteID, privacy: .public) ended partial after a relaunch")
      }
      _ = sealPending(in: &journal)
    }
    for chunk in try store.unacknowledgedChunks(logger: logger) {
      transport.send(chunk)
    }
  }

  /// Ends a Recording the killed app left open. The audio its open Chunk
  /// holds becomes the partial final Chunk, waiting to be sealed; with no
  /// such audio the final Chunk is empty. Either way it keeps the open
  /// Chunk's Marks.
  private func endOpenChunk(of journal: inout RecordingJournal) {
    let key = ChunkKey(noteID: journal.recording.noteID, sequence: journal.nextSequence)
    guard
      FileManager.default.fileExists(
        atPath: store.openFileURL(for: key).path(percentEncoded: false))
    else {
      do {
        _ = try emptyFinalChunk(of: &journal, isPartial: true)
      } catch {
        logger.fault(
          "Recording \(key.noteID, privacy: .public) could not write its final Chunk: \(error)")
      }
      return
    }
    journal.pendingChunks.append(
      PendingChunk(
        sequence: key.sequence, startMilliseconds: journal.endMilliseconds,
        durationMilliseconds: nil, isFinal: true, isPartial: true,
        marks: journal.openChunkMarks))
    journal.nextSequence += 1
    journal.openChunkMarks = []
    journal.isFinished = true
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
    // Alert in the same actor step that sealed the final Chunk: `source.stop()`
    // suspends, and the actor is reentrant, so an alert raised after it could
    // land behind another Recording's events.
    if let alert { alerts?.raise(alert) }
    logger.notice(
      "Recording \(current.noteID, privacy: .public) finished with \(current.journal.nextSequence) Chunks, \(current.journal.endMilliseconds) ms of audio"
    )
    await source.stop()
  }

  private func receive(_ frames: AudioFrames) {
    switch phase {
    case .idle, .paused, .interrupted:
      return
    case .stopping:
      session?.heldBack.append(contentsOf: frames.samples)
    case .recording:
      inputLevel?(InputLevel.of(frames.samples))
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
          current.chunk = try openChunk(in: current)
        } catch {
          logger.fault(
            "Recording \(current.noteID, privacy: .public) could not open Chunk \(current.journal.nextSequence): \(error)"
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

  private func openChunk(in session: Session) throws -> OpenChunk {
    let sequence = session.journal.nextSequence
    let url = try store.prepareOpenFile(
      for: ChunkKey(noteID: session.noteID, sequence: sequence))
    return OpenChunk(
      sequence: sequence, startFrame: session.closedFrames, openFileURL: url,
      writer: try OpenChunkFile(url: url, format: format))
  }

  /// Closes the open Chunk and seals it: encoded, saved with the journal
  /// and handed to the transport, together with any earlier Chunk still
  /// waiting. A Chunk that cannot be sealed yet keeps its sequence and its
  /// PCM file, and waits in the journal for the next try.
  private func closeOpenChunk(in session: inout Session, isFinal: Bool, isPartial: Bool) {
    guard let chunk = session.chunk else { return }
    chunk.writer.close()
    session.chunk = nil
    session.closedFrames = chunk.startFrame + chunk.frameCount
    let start = milliseconds(frames: chunk.startFrame)
    let end = milliseconds(frames: session.closedFrames)
    session.journal.pendingChunks.append(
      PendingChunk(
        sequence: chunk.sequence, startMilliseconds: start, durationMilliseconds: end - start,
        isFinal: isFinal, isPartial: isPartial, marks: session.journal.openChunkMarks))
    session.journal.nextSequence = chunk.sequence + 1
    session.journal.endMilliseconds = end
    session.journal.openChunkMarks = []
    session.journal.isFinished = isFinal
    for sealed in sealPending(in: &session.journal) {
      transport.send(sealed)
    }
  }

  /// Seals every Chunk of the journal that is waiting, in sequence order,
  /// and returns those sealed. One that fails stays in the journal, which is
  /// saved so a relaunch tries it again.
  private func sealPending(in journal: inout RecordingJournal) -> [Chunk] {
    let noteID = journal.recording.noteID
    var sealed: [Chunk] = []
    for pending in journal.pendingChunks {
      var after = journal
      after.pendingChunks.removeAll { $0.sequence == pending.sequence }
      do {
        sealed.append(try seal(pending, journal: after))
        journal = after
      } catch {
        logger.fault(
          "Chunk \(noteID, privacy: .public)/\(pending.sequence) kept as PCM: \(error)")
      }
    }
    if !journal.pendingChunks.isEmpty {
      do {
        try store.save(journal)
      } catch {
        logger.fault(
          "Recording \(noteID, privacy: .public) did not save its waiting Chunks: \(error)")
      }
    }
    return sealed
  }

  /// Encodes a closed Chunk's PCM file, saves its metadata with `journal`,
  /// and only then removes the PCM file. Throws, keeping the PCM file, when
  /// either step fails.
  private func seal(_ pending: PendingChunk, journal: RecordingJournal) throws -> Chunk {
    let key = ChunkKey(noteID: journal.recording.noteID, sequence: pending.sequence)
    let open = store.openFileURL(for: key)
    let audio = store.fileURL(for: key)
    let frames = try ChunkEncoding.encode(open, to: audio, format: format)
    let metadata = ChunkMetadata(
      recording: journal.recording, sequence: pending.sequence,
      startMilliseconds: pending.startMilliseconds,
      durationMilliseconds: pending.durationMilliseconds ?? milliseconds(frames: frames),
      isFinal: pending.isFinal, marks: pending.marks, isPartial: pending.isPartial)
    try store.record(closed: metadata, journal: journal)
    discardUnusedFile(open)
    return Chunk(metadata: metadata, file: audio)
  }

  /// Ends a Recording that has no open Chunk with a Chunk of no audio, which
  /// only carries the final and partial flags.
  private func sealEmptyFinalChunk(in session: inout Session, isPartial: Bool) {
    let noteID = session.noteID
    do {
      transport.send(try emptyFinalChunk(of: &session.journal, isPartial: isPartial))
    } catch {
      logger.fault(
        "Recording \(noteID, privacy: .public) could not write its final Chunk: \(error)")
    }
  }

  /// Writes and records a final Chunk of no audio at the journal's next
  /// sequence, carrying the Marks of the open Chunk, if any. The journal
  /// moves on only when it is recorded.
  private func emptyFinalChunk(
    of journal: inout RecordingJournal, isPartial: Bool
  ) throws -> Chunk {
    let key = ChunkKey(noteID: journal.recording.noteID, sequence: journal.nextSequence)
    let url = try store.prepareFile(for: key)
    try ChunkEncoding.writeEmpty(to: url, format: format)
    let metadata = ChunkMetadata(
      recording: journal.recording, sequence: key.sequence,
      startMilliseconds: journal.endMilliseconds, durationMilliseconds: 0, isFinal: true,
      marks: journal.openChunkMarks, isPartial: isPartial)
    var after = journal
    after.nextSequence += 1
    after.openChunkMarks = []
    after.isFinished = true
    try store.record(closed: metadata, journal: after)
    journal = after
    return Chunk(metadata: metadata, file: url)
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
