import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import UniformTypeIdentifiers
import os

/// The audio files the Wearer already has, from Files or shared into
/// WristNote: access to each while it waits and is read, and the words for
/// one that fails. `queue` imports them, and removes the shared ones after.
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
  ///   - waiting: Called when the pipeline has no room for an import's
  ///     Chunks, and when it has taken them (`LocalChunkTransport`).
  ///   - delete: Deletes the Note a cancelled import had begun.
  init(
    receive: @escaping @Sendable (Chunk) async throws -> Void,
    waiting: @escaping @Sendable (UUID, Bool) -> Void,
    delete: @escaping @Sendable (UUID) async -> Void
  ) {
    let store: ChunkStore?
    do {
      store = ChunkStore(directory: try PhoneStorage.imports())
    } catch {
      Self.logger.error("Imports have nowhere to go: \(error)")
      store = nil
    }
    queue = AudioImportQueue(
      store: store, sharedFiles: Self.sharedFiles, receive: receive, waiting: waiting,
      delete: delete)
  }

  /// Where the system puts its copy of a file shared into WristNote (the app
  /// does not open documents in place).
  private static let sharedFiles = URL.documentsDirectory.appending(
    path: "Inbox", directoryHint: .isDirectory)

  /// Imports a file the Wearer picked in Files, whose URL is security-scoped
  /// and stays where it is, or one shared into WristNote.
  func add(_ url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    queue.add(url) {
      if scoped { url.stopAccessingSecurityScopedResource() }
    }
  }

  func pickerFailed() {
    queue.problem = .notOpened
  }
}

extension AudioImportQueue.Problem {
  var words: LocalizedStringResource {
    switch self {
    case .cannotSave: "Can’t save Recordings."
    case .empty: "This file has no audio."
    case .unreadable: "It’s damaged or not an audio format iPhone can read."
    case .notOpened: "That file couldn’t be opened."
    case .cutShort: "The rest couldn’t be read."
    }
  }

  var title: LocalizedStringResource {
    self == .cutShort ? "Only Part Was Imported" : "Can’t Import This File"
  }
}
