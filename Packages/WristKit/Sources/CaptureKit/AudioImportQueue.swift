import Foundation
import NoteKit
import Observation
import TransferKit
import os

/// Imports audio files one at a time, in the order they were added: each
/// becomes one Recording in Mode Auto and goes through the same pipeline as a
/// Recording made on the Watch or the iPhone. Files shared into the app are
/// its own copies, kept until their audio is in a Recording: the first thing
/// it does is import those an earlier run left, reading on into the same
/// Recording where the app's death cut one short. An import whose file is not
/// the app's is ended as a partial Note.
@MainActor @Observable
public final class AudioImportQueue {
  /// Why a file did not become a Note; the app has the words.
  public enum Problem: Hashable, Sendable {
    /// This iPhone has nowhere to keep the Recording, or no room.
    case cannotSave
    /// The file has no audio in it.
    case empty
    /// Not audio this iPhone can decode.
    case unreadable
    case notOpened
    /// The file could not be read to its end: what was read is a partial Note.
    case cutShort
  }

  /// Files longer than this show how far they have been read; shorter ones
  /// are over before a fraction means anything.
  nonisolated static let determinateAfter: Duration = .seconds(60)

  /// The name of the file being imported, extension included, while one is.
  public var importing: String? { importingFile?.lastPathComponent }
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

  private var importingFile: URL?
  @ObservationIgnored private let destination: Destination?
  @ObservationIgnored private let sharedFiles: URL?
  @ObservationIgnored private let delete: @Sendable (UUID) async -> Void
  @ObservationIgnored private var waiting: [Waiting] = []
  /// The one piece of work under way: recovery at first, then each file.
  /// Nothing else starts while it is set.
  @ObservationIgnored private var current: (id: UUID, task: Task<Void, Never>)?
  /// How many relaunches in a row may read on from a file without getting
  /// further: one that ends the app each time must not do so for ever.
  nonisolated static let maximumResumes = 3
  private nonisolated static let logger = Logger(category: "AudioImport")

  /// - Parameters:
  ///   - store: Keeps an import's Chunks until the pipeline has them; nil
  ///     when there is nowhere to, and every file then fails.
  ///   - sharedFiles: The folder the system puts files shared into the app
  ///     in. They are the app's to remove once imported.
  ///   - receive: Hands a closed Chunk to the Note pipeline and returns once
  ///     it is stored.
  ///   - waiting: Called when the pipeline has no room for an import's
  ///     Chunks, and when it has taken them (`LocalChunkTransport`).
  ///   - delete: Deletes the Note a cancelled import had begun.
  public init(
    store: ChunkStore?,
    sharedFiles: URL? = nil,
    receive: @escaping @Sendable (Chunk) async throws -> Void,
    waiting: @escaping @Sendable (UUID, Bool) -> Void = { _, _ in },
    delete: @escaping @Sendable (UUID) async -> Void
  ) {
    self.delete = delete
    self.sharedFiles = sharedFiles
    destination = store.map { store in
      Destination(
        store: store,
        transport: LocalChunkTransport(
          receive: receive, waiting: waiting, acknowledge: { try store.acknowledge($0) }))
    }
    // Before any file: recovery ends every Recording it finds open in the
    // store, which one being imported would be.
    if let destination {
      begin(UUID()) {
        do {
          let left = try await Self.recover(destination, sharedFiles: sharedFiles)
          self.waiting.insert(
            contentsOf: left.filter { !self.isQueued($0) }.map { Waiting(file: $0, finished: {}) },
            at: 0)
        } catch {
          Self.logger.error("Stored imports were not recovered: \(error)")
        }
      }
    }
  }

  /// Imports `file` once those added before it are done. `finished` is called
  /// when it has been read, failed or was cancelled, so the caller can let go
  /// of the file. A shared file that is waiting, being read or already
  /// imported and gone is not taken twice: the relaunch may have found it
  /// before the system hands it over.
  public func add(_ file: URL, finished: @escaping @MainActor () -> Void = {}) {
    if isShared(file) {
      guard !isQueued(file),
        FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
      else {
        finished()
        return
      }
      Self.protect(file)
    }
    waiting.append(Waiting(file: file, finished: finished))
    startNext()
  }

  /// Stops the file being imported and removes what it had become; files
  /// waiting after it still import.
  public func cancel() {
    guard importing != nil else { return }
    current?.task.cancel()
  }

  private func isShared(_ file: URL) -> Bool {
    guard let sharedFiles else { return false }
    return file.deletingLastPathComponent().resolvingSymlinksInPath().path()
      == sharedFiles.resolvingSymlinksInPath().path()
  }

  /// Whether a shared file is waiting or being imported.
  private func isQueued(_ file: URL) -> Bool {
    (waiting.map(\.file) + [importingFile].compactMap(\.self)).contains {
      isShared($0) && $0.lastPathComponent == file.lastPathComponent
    }
  }

  private func begin(_ id: UUID, _ work: @escaping @MainActor () async -> Void) {
    let task = Task {
      await work()
      current = nil
      importingFile = nil
      fraction = nil
      startNext()
    }
    current = (id, task)
  }

  private func startNext() {
    guard current == nil, !waiting.isEmpty else { return }
    let next = waiting.removeFirst()
    importingFile = next.file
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
    let isOurCopy = isShared(next.file)
    do {
      let recordedAt = await AudioFileImport.recordedAt(next.file)
      let noteID = try await AudioFileImport.record(
        next.file, recordedAt: recordedAt, transport: destination.transport,
        store: destination.store, isOurCopy: isOurCopy
      ) { [weak self] progress in
        guard progress.total > Self.determinateAfter else { return }
        Task { @MainActor in self?.show(progress.fraction, of: next.id) }
      }
      imported = noteID
      Self.logger.notice("Imported a file as note \(noteID, privacy: .public)")
    } catch AudioFileImport.ImportError.cutShort(let noteID) {
      // Reading on would fail the same way every time, so our copy went too.
      imported = noteID
      problem = .cutShort
    } catch AudioFileImport.ImportError.cancelled(let noteID) {
      if isOurCopy { Self.removeIfThere(next.file) }
      await delete(noteID)
      Self.logger.notice("Import of note \(noteID, privacy: .public) cancelled")
    } catch AudioFileImport.ImportError.empty {
      if isOurCopy { Self.removeIfThere(next.file) }
      problem = .empty
    } catch AudioFileImport.ImportError.unreadable {
      if isOurCopy { Self.removeIfThere(next.file) }
      problem = .unreadable
    } catch AudioFileImport.ImportError.notOpened {
      problem = .notOpened
    } catch AudioFileImport.ImportError.notSaved(let noteID) {
      // Our copy stays for the next launch, when there may be room.
      await delete(noteID)
      problem = .cannotSave
    } catch {
      Self.logger.error("Import failed: \(error)")
      problem = .cannotSave
    }
  }

  /// Progress arrives a moment late, so it may be of the file before.
  private func show(_ fraction: Double, of id: UUID) {
    guard current?.id == id else { return }
    self.fraction = fraction
  }

  /// Finishes what the app's death left and returns the shared files still to
  /// import, oldest first. One whose Recording is complete, or that never gets
  /// further, is removed. Encodes what is left, so never on the main actor.
  @concurrent private static func recover(
    _ destination: Destination, sharedFiles: URL?
  ) async throws -> [URL] {
    var left: [URL] = []
    var done: [URL] = []
    var resumed: Set<Int> = []
    let journals = try destination.store.journals()
    for file in try filesLeft(in: sharedFiles) {
      let number = AudioFileImport.fileNumber(file)
      let journal = number.flatMap { number in journals.first { $0.sharedFile == number } }
      if let journal, journal.isFinished || journal.resumesWithoutProgress >= maximumResumes {
        done.append(file)
      } else {
        left.append(file)
        if journal != nil, let number { resumed.insert(number) }
      }
    }
    let stored = StoredRecordings(store: destination.store)
    let unsaved = try stored.recover(sendingTo: destination.transport) {
      $0.sharedFile.map(resumed.contains) ?? false
    }
    for recording in unsaved {
      Task {
        await stored.save(recording, sendingTo: destination.transport) {
          try await Task.sleep(for: Recorder.savingRetryInterval)
        }
      }
    }
    done.forEach(removeIfThere)
    left.forEach(protect)
    return left
  }

  private nonisolated static func filesLeft(in folder: URL?) throws -> [URL] {
    guard let folder,
      FileManager.default.fileExists(atPath: folder.path(percentEncoded: false))
    else { return [] }
    func added(_ file: URL) -> Date {
      let values = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey])
      return values?.addedToDirectoryDate ?? .distantPast
    }
    return try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey],
      options: .skipsHiddenFiles
    )
    .sorted { added($0) < added($1) }
  }

  /// A shared file waits in the class every Recording is kept in (ADR-0006).
  private nonisolated static func protect(_ file: URL) {
    do {
      try StoragePolicy.protect(file)
    } catch {
      logger.error("A shared file was not protected: \(error)")
    }
  }

  nonisolated static func removeIfThere(_ file: URL) {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: file)
    } catch {
      logger.error("A shared file was not removed: \(error)")
    }
  }
}
