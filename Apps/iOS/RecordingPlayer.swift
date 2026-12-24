import AVFoundation
import CaptureKit
import NoteKit
import Observation
import os

/// Plays a Note's reassembled Recording audio: all of it, or the stretch
/// that replays an Item's Evidence or a Segment of the transcript. The whole
/// Recording can pause where it is and move to another moment, for the
/// Note screen's player. Nothing plays while the `RecordingSession` holds
/// playback.
@MainActor @Observable
final class RecordingPlayer: NSObject, CaptureKit.Playback, AVAudioPlayerDelegate {
  /// What is playing: a Note's whole Recording, or one stretch of it.
  enum Playback: Hashable {
    case recording(UUID)
    case evidence(UUID, item: Int)
    case flag(UUID, index: Int)
    case segment(UUID, segment: Int)

    /// The Note whose Recording plays.
    var noteID: UUID {
      switch self {
      case .recording(let noteID), .evidence(let noteID, _), .flag(let noteID, _),
        .segment(let noteID, _):
        noteID
      }
    }
  }

  private(set) var playing: Playback?
  /// The Note whose whole Recording is paused, ready to go on where it was.
  private(set) var pausedNoteID: UUID?
  private(set) var problem: LocalizedStringResource?
  /// What the Wearer tried to play when `problem` was left, so the screen
  /// says it beside that control.
  private(set) var failedPlayback: Playback?
  @ObservationIgnored private var player: AVAudioPlayer?
  @ObservationIgnored private var stopTask: Task<Void, Never>?
  @ObservationIgnored private var isHeld = false

  var playingNoteID: UUID? {
    if case .recording(let noteID) = playing { noteID } else { nil }
  }

  func toggle(_ note: Note) {
    toggle(.recording(note.id), of: note, from: 0, for: nil)
  }

  /// Where the Note's whole Recording is, in seconds, while it plays or is
  /// paused; nil when it is not loaded.
  func position(of noteID: UUID) -> TimeInterval? {
    guard playing == .recording(noteID) || pausedNoteID == noteID, let player else { return nil }
    return player.currentTime
  }

  /// Plays the Note's whole Recording, or pauses it where it is: from where
  /// it was paused, or else from `start`.
  func playOrPause(_ note: Note, from start: TimeInterval) {
    if playing == .recording(note.id) {
      player?.pause()
      playing = nil
      pausedNoteID = note.id
    } else if pausedNoteID == note.id, let player, player.play() {
      pausedNoteID = nil
      playing = .recording(note.id)
    } else {
      toggle(.recording(note.id), of: note, from: start, for: nil)
    }
  }

  /// Moves the Note's whole Recording, playing or paused, to `seconds`.
  func seek(_ noteID: UUID, to seconds: TimeInterval) {
    guard playing == .recording(noteID) || pausedNoteID == noteID else { return }
    player?.currentTime = seconds
  }

  /// Plays the stretch `replay` of the Note's Recording, or stops it if it
  /// is already playing.
  func toggle(_ playback: Playback, of note: Note, replay: EvidenceReplay) {
    toggle(
      playback, of: note, from: Double(replay.startMilliseconds) / 1000,
      for: .milliseconds(replay.durationMilliseconds))
  }

  private func toggle(
    _ playback: Playback, of note: Note, from start: Double, for duration: Duration?
  ) {
    if playing == playback {
      stop()
      return
    }
    stop()
    guard !isHeld else {
      problem = LocalizedStringResource("Can’t play while recording.")
      failedPlayback = playback
      // Said, then gone: the Recording may run for an hour.
      stopTask = Task { [weak self] in
        guard (try? await Task.sleep(for: .seconds(6))) != nil else { return }
        self?.stop()
      }
      return
    }
    guard let recording = note.recording, recording.hasAudio else { return }
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback)
      try AVAudioSession.sharedInstance().setActive(true)
      let player = try AVAudioPlayer(
        contentsOf: PhoneStorage.audio().appending(path: recording.audioFileName))
      player.delegate = self
      player.currentTime = start
      guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
      self.player = player
      playing = playback
      problem = nil
      failedPlayback = nil
      if let duration {
        stopTask = Task { [weak self] in
          try? await Task.sleep(for: duration)
          guard !Task.isCancelled, self?.playing == playback else { return }
          self?.stop()
        }
      }
    } catch {
      Logger(category: "RecordingPlayer").error(
        "Recording for note \(note.id, privacy: .public) did not play: \(error)")
      problem = LocalizedStringResource("This Recording can’t be played.")
      failedPlayback = playback
    }
  }

  /// Stops a Recording of one of `noteIDs`, such as Notes being deleted.
  func stop(ifPlayingAnyOf noteIDs: some Sequence<UUID>) {
    guard let playing, noteIDs.contains(playing.noteID) else { return }
    stop()
  }

  /// Stops what plays, and clears a problem the last attempt left, so it
  /// does not stay on screen after the Wearer moved on.
  func stop() {
    stopTask?.cancel()
    stopTask = nil
    player?.stop()
    player = nil
    playing = nil
    pausedNoteID = nil
    problem = nil
    failedPlayback = nil
  }

  /// A Recording takes the audio session, which this player never
  /// deactivates.
  func hold() {
    isHeld = true
    stop()
  }

  func endHold() {
    // What could not play during the Recording can now.
    if isHeld { stop() }
    isHeld = false
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    let finished = ObjectIdentifier(player)
    Task { @MainActor in
      // Something else may have started since.
      guard let current = self.player, ObjectIdentifier(current) == finished else { return }
      self.stop()
    }
  }
}
