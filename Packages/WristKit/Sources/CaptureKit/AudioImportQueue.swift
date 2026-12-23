import Foundation
import NoteKit
import Observation
import TransferKit
import os

/// Imports audio files one at a time, in the order they were added: each
/// becomes one Recording in Mode Auto and goes through the same pipeline as a
/// Recording made on the Watch or the iPhone. Before the first, it finishes
/// what the app's death left of an import, kept as a partial Note.
@MainActor @Observable
public final class AudioImportQueue {
  /// Why a file did not become a Note; the app has the words.
  public enum Problem: Hashable, Sendable {
    /// This iPhone has nowhere to keep the Recording.
    case cannotSave
    /// The file has no audio in it.
    case empty
    /// Not audio this iPhone can decode.
    case unreadable
    case notOpened
  }

  /// Files longer than this show how far they have been read; shorter ones
  /// are over before a fraction means anything.
  nonisolated static let determinateAfter: Duration = .seconds(60)

  /// The name of the file being imported, extension included, while one is.
  public private(set) var importing: String?
  /// How much of a long file has been read, 0 to 1; nil for a short file
  /// or before reading starts.
  public private(set) var fraction: Double?
  /// The last file that failed; it stays, whatever imports after it, until
  /// the Wearer has read it and it is set to nil.
  public var problem: Problem?
  /// The Note the last finished import became, for the list to scroll to:
  /// it is filed under the file's own date, which may be far down.
  public private(set) var imported: UUID?

  private struct Waiting {
    let id = UUID()
    let file: URL
    let finished: @MainActor () -> Void
  }

  private struct Destination {
    let store: ChunkStore
    let transport: LocalChunkTransport
  }

  @ObservationIgnored private let destination: Destination?
  @ObservationIgnored private let delete: @Sendable (UUID) async -> Void
  @ObservationIgnored private var waiting: [Waiting] = []
  /// The one piece of work under way: recovery at first, then each file.
  /// Nothing else starts while it is set.
  @ObservationIgnored private var current: (id: UUID, task: Task<Void, Never>)?
  private let logger = Logger(category: "AudioImport")

  /// - Parameters:
  ///   - store: Keeps an import's Chunks until the pipeline has them; nil
  ///     when there is nowhere to, and every file then fails.
  ///   - receive: Hands a closed Chunk to the Note pipeline and returns once
  ///     it is stored.
  ///   - delete: Deletes the Note a cancelled import had begun.
  public init(
    store: ChunkStore?,
    receive: @escaping @Sendable (Chunk) async throws -> Void,
    delete: @escaping @Sendable (UUID) async -> Void
  ) {
    self.delete = delete
    destination = store.map { store in
      Destination(
        store: store,
        transport: LocalChunkTransport(
          receive: receive, acknowledge: { try store.acknowledge($0) }))
    }
    // Before any file: recovery ends every Recording it finds open in the
    // store, which one being imported would be.
    if let destination {
      begin(UUID()) { [logger] in
        do {
          try await Self.recover(destination)
        } catch {
          logger.error("Stored imports were not recovered: \(error)")
        }
      }
    }
  }

  /// Imports `file` once those added before it are done. `finished` is called
  /// when it has been read, failed or was cancelled, so the caller can let go
  /// of the file.
  public func add(_ file: URL, finished: @escaping @MainActor () -> Void = {}) {
    waiting.append(Waiting(file: file, finished: finished))
    startNext()
  }

  /// Stops the file being imported and removes what it had become; files
  /// waiting after it still import.
  public func cancel() {
    guard importing != nil else { return }
    current?.task.cancel()
  }

  private func begin(_ id: UUID, _ work: @escaping @MainActor () async -> Void) {
    let task = Task {
      await work()
      current = nil
      importing = nil
      fraction = nil
      startNext()
    }
    current = (id, task)
  }

  private func startNext() {
    guard current == nil, !waiting.isEmpty else { return }
    let next = waiting.removeFirst()
    importing = next.file.lastPathComponent
    begin(next.id) {
      await self.run(next)
      next.finished()
    }
  }

  private func run(_ next: Waiting) async {
    guard let destination else {
      problem = .cannotSave
      return
    }
    do {
      let recordedAt = await AudioFileImport.recordedAt(next.file)
      let noteID = try await AudioFileImport.record(
        next.file, recordedAt: recordedAt, transport: destination.transport,
        store: destination.store
      ) { [weak self] progress in
        guard progress.total > Self.determinateAfter else { return }
        Task { @MainActor in self?.show(progress.fraction, of: next.id) }
      }
      imported = noteID
      logger.notice("Imported a file as note \(noteID, privacy: .public)")
    } catch AudioFileImport.ImportError.cancelled(let noteID) {
      await delete(noteID)
      logger.notice("Import of note \(noteID, privacy: .public) cancelled")
    } catch AudioFileImport.ImportError.empty {
      problem = .empty
    } catch AudioFileImport.ImportError.unreadable {
      problem = .unreadable
    } catch {
      logger.error("Import failed: \(error)")
      problem = .notOpened
    }
  }

  /// Progress arrives a moment late, so it may be of the file before.
  private func show(_ fraction: Double, of id: UUID) {
    guard current?.id == id else { return }
    self.fraction = fraction
  }

  /// Encodes what is left, so never on the main actor.
  @concurrent private static func recover(_ destination: Destination) async throws {
    try StoredRecordings(store: destination.store).recover(sendingTo: destination.transport)
  }
}
