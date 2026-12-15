import AVFAudio
import Foundation
import NoteKit
import Observation
import os

/// Plays an Item's Evidence clip on the Watch. Never while a Recording is
/// open: the Recording owns the audio session, and capture comes first.
@MainActor @Observable
final class EvidencePlayer: NSObject, AVAudioPlayerDelegate {
  private(set) var playing: URL?
  private(set) var problem: LocalizedStringResource?
  @ObservationIgnored private var player: AVAudioPlayer?
  private let logger = Logger(category: "EvidencePlayer")

  func toggle(_ clip: URL, isRecordingOpen: Bool) async {
    if playing == clip {
      stop()
      return
    }
    stop()
    guard !isRecordingOpen else {
      problem = LocalizedStringResource("Stop recording to replay.")
      return
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback)
      guard try await session.activate(options: []) else {
        problem = LocalizedStringResource("No speaker or headphones to play on.")
        return
      }
      let player = try AVAudioPlayer(contentsOf: clip)
      player.delegate = self
      guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
      self.player = player
      playing = clip
      problem = nil
    } catch {
      logger.error("Evidence clip did not play: \(error)")
      problem = LocalizedStringResource("This Evidence can't be played.")
    }
  }

  func stop() {
    guard let player else { return }
    player.stop()
    self.player = nil
    playing = nil
    do {
      try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
      logger.error("Audio session not released after Evidence: \(error)")
    }
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in self.stop() }
  }
}
