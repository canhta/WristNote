import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import UniformTypeIdentifiers
import os

/// The audio files the Wearer already has, from Files or shared into
/// WristNote: access to each while it waits and is read, and the words for
/// one that fails. `queue` imports them.
@MainActor @Observable
final class AudioImportModel {
  /// What the Files picker offers: any audio, which covers m4a, mp3, wav,
  /// aiff and caf.
  static let contentTypes: [UTType] = [.audio]

  let queue: AudioImportQueue
  private static let logger = Logger(category: "AudioImport")

  /// - Parameters:
  ///   - receive: Hands a closed Chunk to the Note pipeline and returns once
  ///     it is stored.
  ///   - delete: Deletes the Note a cancelled import had begun.
  init(
    receive: @escaping @Sendable (Chunk) async throws -> Void,
    delete: @escaping @Sendable (UUID) async -> Void
  ) {
    let store: ChunkStore?
    do {
      store = ChunkStore(directory: try PhoneStorage.imports())
    } catch {
      Self.logger.error("Imports have nowhere to go: \(error)")
      store = nil
    }
    queue = AudioImportQueue(store: store, receive: receive, delete: delete)
  }

  /// Imports a file the Wearer picked in Files. The picker's URL is
  /// security-scoped and stays where it is.
  func importPicked(_ url: URL) {
    add(url, isOurCopy: false)
  }

  /// Imports a file shared into WristNote. The system hands the app its own
  /// copy in the app's container (the app does not open documents in place),
  /// which goes once its audio is in a Recording; a file anywhere else is
  /// left alone.
  func importShared(_ url: URL) {
    let container = URL.documentsDirectory.standardizedFileURL.path(percentEncoded: false)
    let isOurCopy = url.standardizedFileURL.path(percentEncoded: false).hasPrefix(container)
    add(url, isOurCopy: isOurCopy)
  }

  func pickerFailed() {
    queue.problem = .notOpened
  }

  private func add(_ url: URL, isOurCopy: Bool) {
    let scoped = url.startAccessingSecurityScopedResource()
    queue.add(url) {
      if scoped { url.stopAccessingSecurityScopedResource() }
      if isOurCopy { Self.remove(url) }
    }
  }

  private static func remove(_ url: URL) {
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      logger.error("A shared file's copy was not removed: \(error)")
    }
  }
}

extension AudioImportQueue.Problem {
  var words: LocalizedStringResource {
    switch self {
    case .cannotSave: "Can’t save Recordings."
    case .empty: "This file has no audio."
    case .unreadable: "Try an m4a, mp3 or wav file."
    case .notOpened: "That file couldn’t be opened."
    }
  }
}
