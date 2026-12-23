import AVFAudio
import CaptureKit
import Foundation
import NoteKit
import Observation
import os

/// Plays an Item's Evidence clip on the Watch. Never while the
/// `RecordingSession` holds playback: the Recording owns the audio session
/// then, and capture comes first.
@MainActor @Observable
final class EvidencePlayer: NSObject, Playback, AVAudioPlayerDelegate {
  private(set) var playing: URL?
  /// Why `problemClip`, the last clip asked for, does not play.
  private(set) var problem: LocalizedStringResource?
  private(set) var problemClip: URL?
  @ObservationIgnored private var player: AVAudioPlayer?
  /// The clip waiting for the audio session to activate; nil once it plays,
  /// or was stopped before it could.
  @ObservationIgnored private var starting: UUID?
  @ObservationIgnored private var isHeld = false
  private let logger = Logger(category: "EvidencePlayer")

  func toggle(_ clip: URL) async {
    if playing == clip {
      stop()
      return
    }
    stop()
    problem = nil
    problemClip = clip
    guard !isHeld else {
      problem = LocalizedStringResource("Stop recording to replay.")
      return
    }
    let start = UUID()
    starting = start
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback)
      let isActive = try await session.activate(options: [])
      guard starting == start else {
        // Stopped while the session activated, by the Wearer or a Recording.
        if isActive, starting == nil, player == nil { deactivateSession() }
        return
      }
      defer { starting = nil }
      guard isActive else {
        problem = LocalizedStringResource("No speaker or headphones.")
        return
      }
      let player = try AVAudioPlayer(contentsOf: clip)
      player.delegate = self
      guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
      self.player = player
      playing = clip
    } catch {
      logger.error("Evidence clip did not play: \(error)")
      guard starting == start else { return }
      starting = nil
      problem = LocalizedStringResource("Can’t play this Evidence.")
    }
  }

  func stop() {
    starting = nil
    guard let player else { return }
    player.stop()
    self.player = nil
    playing = nil
    deactivateSession()
  }

  func hold() {
    isHeld = true
    stop()
  }

  func endHold() {
    isHeld = false
  }

  /// Lets other audio go on, unless a Recording has the session now.
  private func deactivateSession() {
    guard !isHeld else { return }
    do {
      try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
      logger.error("Audio session not released after Evidence: \(error)")
    }
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    let finished = ObjectIdentifier(player)
    Task { @MainActor in
      // Another clip may have started since.
      guard let current = self.player, ObjectIdentifier(current) == finished else { return }
      self.stop()
    }
  }
}
