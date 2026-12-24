import CryptoKit
import EngineKit
import Foundation
import PipelineKit
import SpeakerKit

/// The app's speaker finder, asked once per audio in a process: the same audio
/// gives the same turns, and every run and both sides of a compare hear it.
actor HeardVoices: SpeakerFinder {
  static let shared = HeardVoices()

  private var found: [SHA256.Digest: Task<[SpeakerTurn], any Error>] = [:]

  func turns(in audio: URL) async throws -> [SpeakerTurn] {
    let digest = SHA256.hash(data: try Data(contentsOf: audio))
    let task = found[digest] ?? Task { try await DeviceSpeakerFinder().turns(in: audio) }
    found[digest] = task
    return try await task.value
  }
}
