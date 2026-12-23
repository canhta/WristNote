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
/// its sequence and its PCM file, and is tried again at the next Chunk, every
/// `savingRetryInterval` once the Recording has ended, and after a relaunch
/// (ADR-0007).
///
/// While audio cannot be written at all, as when storage is full, the
/// Recording stays open and says so (`RecordingAlert.notSaving`), a new Chunk
/// is tried every `savingRetryInterval`, and what was not written makes the
/// Recording partial.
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
    /// Audio was heard that could not be written.
    var isMissingAudio = false

    var noteID: UUID { journal.recording.noteID }

    var recordedFrames: Int {
      chunk.map { $0.startFrame + $0.frameCount } ?? closedFrames
    }
  }

  /// An ended Recording that is not wholly saved yet.
  private struct Unsaved {
    var journal: RecordingJournal
    let isPartial: Bool

    var isSaved: Bool { journal.isFinished && journal.pendingChunks.isEmpty }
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
  private let stored: StoredRecordings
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
  /// Set while the audio cannot be written: when to try again.
  private var savingRetry: Deadline?
  /// Ended Recordings with audio still to be saved, each tried again until
  /// it is.
  private var unsaved: [Unsaved] = []
  private var unsavedTimer: Task<Void, Never>?
  private var undoTimer: Task<Void, Never>?
  private var interruptionTimer: Task<Void, Never>?
  private var interruptionDeadline: Deadline?
  private let logger = Logger(category: "Recorder")

  /// How often a new Chunk is tried while the audio cannot be written, and
  /// what an ended Recording still has to save.
  static let savingRetryInterval: Duration = .seconds(2)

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
    stored = StoredRecordings(store: store, format: format)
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
    try await start(mode: mode, startedAt: startedAt, fileName: fileName, sharedFile: nil)
  }

  /// `sharedFile` is the file being imported when the app owns it, so a
  /// relaunch can read on from it (`RecordingJournal.sharedFile`).
  func start(mode: Mode, startedAt: Date?, fileName: String?, sharedFile: Int?)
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
          source: recordedOn, fileName: fileName),
        sharedFile: sharedFile))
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

  /// Carries on an import the app's death cut short, from the end of its last
  /// closed Chunk: the source gives the audio from there on. The Chunk that
  /// was open is recorded again from the file, once audio for it arrives.
  func resume(_ journal: RecordingJournal) async throws -> UUID {
    guard phase == .idle, !isStarting else { throw RecorderError.alreadyRecording }
    let noteID = journal.recording.noteID
    var resumed = Session(journal: journal)
    resumed.journal.resumesWithoutProgress += 1
    resumed.closedFrames = format.frames(milliseconds: journal.endMilliseconds)
    try store.save(resumed.journal)
    session = resumed
    phase = .recording(noteID: noteID)
    do {
      try await source.start(format: format) { [weak self] frames in
        await self?.receive(frames)
      }
    } catch {
      session = nil
      phase = .idle
      throw error
    }
    logger.notice("Import \(noteID, privacy: .public) resumed")
    return noteID
  }

  /// False while a Recording is open and its audio cannot be written.
  var isSaving: Bool { savingRetry == nil }

  /// Whether the open Recording lacks audio that could not be written.
  var isMissingAudio: Bool { session?.isMissingAudio ?? false }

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
      savingRetry = nil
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
  /// which has nothing to take back. It is partial when the file could not be
  /// read to its end.
  public func finish(isPartial: Bool = false) async {
    guard phase != .idle else { return }
    await finish(isPartial: isPartial, alert: nil)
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
    savingRetry = nil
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
    savingRetry = nil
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
          stored.discardUnusedFile(chunk.openFileURL)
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
      savingRetry = nil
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
    let time = format.milliseconds(frames: chunk.startFrame + chunk.frameCount)
    current.journal.openChunkMarks.append(time)
    session = current
    save(current.journal)
    return time
  }

  private func save(_ journal: RecordingJournal) {
    do {
      try store.save(journal)
    } catch {
      let noteID = journal.recording.noteID
      logger.error("Recording \(noteID, privacy: .public) did not save its journal: \(error)")
    }
  }

  /// After a relaunch: finishes what the app's death cut short and resends
  /// what the iPhone has not acknowledged (`StoredRecordings.recover`). Call
  /// it before the transport's session is activated.
  public func recoverStoredRecordings() throws {
    guard phase == .idle else { return }
    try stored.recover(sendingTo: transport)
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
    savingRetry = nil
    session = nil
    phase = .idle
    let isPartial = isPartial || current.isMissingAudio
    closeOpenChunk(in: &current, isFinal: true, isPartial: isPartial)
    var ended = Unsaved(journal: current.journal, isPartial: isPartial)
    if !ended.journal.isFinished { saveRest(of: &ended) }
    current.journal = ended.journal
    // Alert in the same actor step that sealed the final Chunk: `source.stop()`
    // suspends, and the actor is reentrant, so an alert raised after it could
    // land behind another Recording's events.
    if let alert {
      alerts?.raise(alert)
    } else if current.isMissingAudio, ended.isSaved {
      alerts?.raise(.endedMissingAudio(noteID: current.noteID))
    }
    if !ended.isSaved {
      unsaved.append(ended)
      alerts?.raise(.waitingToSave(noteID: current.noteID))
      retryUnsaved()
    }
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
      append(frames.samples[...])
      inputLevel?(isSaving ? InputLevel.of(frames.samples) : 0)
    }
  }

  /// Writes samples into the open Chunk, rotating at exact Chunk boundaries.
  /// A full Chunk is closed only when more audio arrives, so the final Chunk
  /// is never empty unless the whole Recording is. Samples that cannot be
  /// written are dropped until a new Chunk takes them.
  private func append(_ samples: ArraySlice<Float>) {
    guard var current = session else { return }
    var remaining = samples
    while !remaining.isEmpty {
      if current.chunk?.frameCount == framesPerChunk {
        closeOpenChunk(in: &current, isFinal: false, isPartial: false)
      }
      if current.chunk == nil, savingRetry?.hasPassed() == false { break }
      do {
        var chunk = try current.chunk ?? openChunk(in: current)
        current.chunk = chunk
        let count = min(framesPerChunk - chunk.frameCount, remaining.count)
        try chunk.writer.write(remaining.prefix(count))
        chunk.frameCount += count
        current.chunk = chunk
        remaining = remaining.dropFirst(count)
      } catch {
        stopSaving(in: &current, because: error)
        break
      }
      if savingRetry != nil {
        savingRetry = nil
        logger.notice("Recording \(current.noteID, privacy: .public) is saved again")
        // A full disk may have refused the journal too, and a relaunch finds
        // this Chunk only through it.
        save(current.journal)
        alerts?.raise(.savingAgain(noteID: current.noteID))
      }
    }
    if !remaining.isEmpty { current.isMissingAudio = true }
    session = current
  }

  /// The audio could not be written: keeps what the open Chunk holds, sets
  /// the next try, and alerts the Wearer the first time.
  private func stopSaving(in session: inout Session, because error: any Error) {
    if let chunk = session.chunk {
      if chunk.frameCount > 0 {
        closeOpenChunk(in: &session, isFinal: false, isPartial: false)
      } else {
        chunk.writer.close()
        stored.discardUnusedFile(chunk.openFileURL)
        session.chunk = nil
      }
    }
    let isFirst = savingRetry == nil
    savingRetry = startDeadline(Self.savingRetryInterval)
    guard isFirst else { return }
    let noteID = session.noteID
    logger.fault("Recording \(noteID, privacy: .public) is not being saved: \(error)")
    alerts?.raise(.notSaving(noteID: noteID))
  }

  private func openChunk(in session: Session) throws -> OpenChunk {
    let sequence = session.journal.nextSequence
    let url = try store.prepareOpenFile(
      for: ChunkKey(noteID: session.noteID, sequence: sequence))
    do {
      return OpenChunk(
        sequence: sequence, startFrame: session.closedFrames, openFileURL: url,
        writer: try OpenChunkFile(url: url, format: format))
    } catch {
      // A file with no header, as a full disk leaves, could never be sealed.
      try? FileManager.default.removeItem(at: url)
      throw error
    }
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
    let start = format.milliseconds(frames: chunk.startFrame)
    let end = format.milliseconds(frames: session.closedFrames)
    session.journal.pendingChunks.append(
      PendingChunk(
        sequence: chunk.sequence, startMilliseconds: start, durationMilliseconds: end - start,
        isFinal: isFinal, isPartial: isPartial, marks: session.journal.openChunkMarks))
    session.journal.nextSequence = chunk.sequence + 1
    session.journal.endMilliseconds = end
    session.journal.openChunkMarks = []
    session.journal.resumesWithoutProgress = 0
    session.journal.isFinished = isFinal
    for sealed in stored.sealPending(in: &session.journal) {
      transport.send(sealed)
    }
  }

  /// Seals and sends what an ended Recording still has waiting. One with no
  /// final Chunk, because a pause or an interruption left none open, ends
  /// with a Chunk of no audio, which only carries the final and partial flags.
  private func saveRest(of ended: inout Unsaved) {
    for sealed in stored.sealPending(in: &ended.journal) {
      transport.send(sealed)
    }
    guard !ended.journal.isFinished else { return }
    do {
      transport.send(
        try stored.emptyFinalChunk(of: &ended.journal, isPartial: ended.isPartial))
    } catch {
      let noteID = ended.journal.recording.noteID
      logger.fault(
        "Recording \(noteID, privacy: .public) could not write its final Chunk: \(error)")
    }
  }

  /// Tries the unsaved Recordings again after `savingRetryInterval`, and so
  /// on until none is left. A suspended app carries on when it is back. The
  /// task keeps the Recorder: an import lets go of its own at the end.
  private func retryUnsaved() {
    guard unsavedTimer == nil, !unsaved.isEmpty else { return }
    let deadline = startDeadline(Self.savingRetryInterval)
    unsavedTimer = Task {
      do {
        try await deadline.wait()
      } catch {
        return
      }
      self.saveUnsaved()
    }
  }

  private func saveUnsaved() {
    unsavedTimer = nil
    var left: [Unsaved] = []
    for var ended in unsaved {
      saveRest(of: &ended)
      if ended.isSaved {
        let noteID = ended.journal.recording.noteID
        logger.notice("Recording \(noteID, privacy: .public) is saved after waiting")
        alerts?.raise(.savedAfterWaiting(noteID: noteID, isPartial: ended.isPartial))
      } else {
        left.append(ended)
      }
    }
    unsaved = left
    retryUnsaved()
  }
}
