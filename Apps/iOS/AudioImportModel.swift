import CaptureKit
import Foundation
import NoteKit
import Observation
import TransferKit
import UniformTypeIdentifiers
import os

/// Imports audio files the Wearer already has, from Files or shared into
/// WristNote, one at a time: each becomes one Recording in Mode Auto and goes
/// through the same pipeline as a Recording made on the Watch or the iPhone.
@MainActor @Observable
final class AudioImportModel {
  /// What the Files picker offers: any audio, which covers m4a, mp3, wav,
  /// aiff and caf.
  static let contentTypes: [UTType] = [.audio]

  /// The name of the file being imported, while one is.
  private(set) var importing: String?
  private(set) var problem: LocalizedStringResource?

  private let store: ChunkStore?
  private let transport: LocalChunkTransport?
  private var queue: [(url: URL, isOurCopy: Bool)] = []
  private static let logger = Logger(category: "AudioImport")

  /// - Parameter receive: Hands a closed Chunk to the Note pipeline and
  ///   returns once it is stored.
  init(receive: @escaping @Sendable (Chunk) async throws -> Void) {
    do {
      let store = ChunkStore(directory: try PhoneStorage.imports())
      let transport = LocalChunkTransport(
        receive: receive, acknowledge: { try store.acknowledge($0) })
      self.store = store
      self.transport = transport
      let recovering = Recorder(
        source: NoAudioSource(), recordedOn: .imported, transport: transport, store: store)
      Task {
        do {
          // An import the app's death cut short is kept as a partial Note.
          try await recovering.recoverStoredRecordings()
        } catch {
          Self.logger.error("Stored imports were not recovered: \(error)")
        }
      }
    } catch {
      store = nil
      transport = nil
    }
  }

  /// Imports a file the Wearer picked in Files. The picker's URL is
  /// security-scoped and stays where it is.
  func importPicked(_ url: URL) {
    enqueue(url, isOurCopy: false)
  }

  /// Imports a file shared into WristNote. The system hands the app its own
  /// copy in the app's container (the app does not open documents in place),
  /// which goes once its audio is in a Recording; a file anywhere else is
  /// left alone.
  func importShared(_ url: URL) {
    let container = URL.documentsDirectory.standardizedFileURL.path(percentEncoded: false)
    let isOurCopy = url.standardizedFileURL.path(percentEncoded: false).hasPrefix(container)
    enqueue(url, isOurCopy: isOurCopy)
  }

  func dismissProblem() {
    problem = nil
  }

  func pickerFailed() {
    problem = LocalizedStringResource("That file couldn't be opened.")
  }

  private func enqueue(_ url: URL, isOurCopy: Bool) {
    queue.append((url, isOurCopy))
    guard importing == nil else { return }
    Task { await drain() }
  }

  private func drain() async {
    while !queue.isEmpty {
      let (url, isOurCopy) = queue.removeFirst()
      await run(url, isOurCopy: isOurCopy)
    }
    importing = nil
  }

  private func run(_ url: URL, isOurCopy: Bool) async {
    guard let store, let transport else {
      problem = LocalizedStringResource("Can't prepare storage for recordings.")
      return
    }
    importing = url.deletingPathExtension().lastPathComponent
    problem = nil
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
      if isOurCopy { Self.remove(url) }
    }
    do {
      let recordedAt = await AudioFileImport.recordedAt(url)
      let noteID = try await AudioFileImport.record(
        url, recordedAt: recordedAt, transport: transport, store: store)
      Self.logger.notice("Imported a file as note \(noteID, privacy: .public)")
    } catch AudioFileImport.ImportError.empty {
      problem = LocalizedStringResource("This file has no audio in it.")
    } catch AudioFileImport.ImportError.unreadable {
      problem = LocalizedStringResource(
        "WristNote can't read this file. Try an audio file such as m4a, mp3 or wav.")
    } catch {
      Self.logger.error("Import failed: \(error)")
      problem = LocalizedStringResource("That file couldn't be opened.")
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

/// The source of a Recorder that only recovers what an import left behind.
private struct NoAudioSource: AudioSource {
  func start(
    format: ChunkFormat, deliver: @escaping @Sendable (AudioFrames) async -> Void
  ) async throws {}

  func stop() async {}
}
