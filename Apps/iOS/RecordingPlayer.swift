import AVFoundation
import NoteKit
import Observation
import os

/// Plays a Note's reassembled Recording audio.
@MainActor @Observable
final class RecordingPlayer: NSObject, AVAudioPlayerDelegate {
  private(set) var playingNoteID: UUID?
  private(set) var problem: String?
  @ObservationIgnored private var player: AVAudioPlayer?

  func toggle(_ note: Note) {
    if playingNoteID == note.id {
      stop()
      return
    }
    stop()
    guard let fileName = note.recording?.audioFileName else { return }
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback)
      try AVAudioSession.sharedInstance().setActive(true)
      let player = try AVAudioPlayer(contentsOf: PhoneStorage.audio().appending(path: fileName))
      player.delegate = self
      guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
      self.player = player
      playingNoteID = note.id
      problem = nil
    } catch {
      Logger(subsystem: "com.canhta.wristnote", category: "RecordingPlayer").error(
        "Recording for note \(note.id, privacy: .public) did not play: \(error)")
      problem = "This Recording can't be played."
    }
  }

  func stop() {
    player?.stop()
    player = nil
    playingNoteID = nil
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in self.stop() }
  }
}
