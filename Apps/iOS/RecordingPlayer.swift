import AVFoundation
import NoteKit
import Observation
import os

/// Plays a Note's reassembled Recording audio: all of it, or the stretch
/// that replays an Item's Evidence or a Segment of the transcript.
@MainActor @Observable
final class RecordingPlayer: NSObject, AVAudioPlayerDelegate {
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
  private(set) var problem: LocalizedStringResource?
  @ObservationIgnored private var player: AVAudioPlayer?
  @ObservationIgnored private var stopTask: Task<Void, Never>?

  var playingNoteID: UUID? {
    if case .recording(let noteID) = playing { noteID } else { nil }
  }

  func toggle(_ note: Note) {
    toggle(.recording(note.id), of: note, from: 0, for: nil)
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
      problem = LocalizedStringResource("This Recording can't be played.")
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
    problem = nil
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in self.stop() }
  }
}
