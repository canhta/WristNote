import Foundation
import NoteKit
import os

/// Engine replies that arrived with no caller waiting, such as after the app
/// was quit mid-upload, kept so the Note's next run can reuse them instead of
/// paying for them again (#49).
///
/// A reply holds Note content, a transcript or a draft, so it is kept like
/// the Note: in a folder per Note with the Note storage protection class
/// (ADR-0006), removed with the Note or when its retention ends, and after a
/// day at most.
public struct KeptReplies: Sendable {
  /// How long a reply nobody asked for again is kept.
  static let lifetime: TimeInterval = 86_400

  private let directory: URL
  private let logger = Logger(category: "KeptReplies")

  /// Opens the store at `directory` and deletes replies older than a day.
  public init(directory: URL) throws {
    self.directory = directory
    try StoragePolicy.createProtectedDirectory(at: directory)
    try removeExpired()
  }

  /// Keeps the reply to the request `key` made for `noteID`.
  func keep(_ data: Data, for key: UploadKey, of noteID: UUID) throws {
    let folder = folder(of: noteID)
    try StoragePolicy.createProtectedDirectory(at: folder)
    let file = folder.appending(path: key.rawValue)
    try data.write(to: file)
    try StoragePolicy.protect(file)
  }

  /// The reply kept for the request `key` made for `noteID`, removed from
  /// the store; nil when there is none. A reply that cannot be read is
  /// logged and removed, and the request is sent again.
  func take(_ key: UploadKey, of noteID: UUID) -> Data? {
    let file = folder(of: noteID).appending(path: key.rawValue)
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      return nil
    }
    let data: Data
    do {
      data = try Data(contentsOf: file)
    } catch {
      logger.error(
        "Kept reply for note \(noteID, privacy: .public) is unreadable, so it is requested again: \(error)"
      )
      remove(file, of: noteID)
      return nil
    }
    remove(file, of: noteID)
    return data
  }

  /// A reply answers once; one that cannot be removed is logged, since it
  /// could answer the same request again.
  private func remove(_ file: URL, of noteID: UUID) {
    do {
      try FileManager.default.removeItem(at: file)
    } catch {
      logger.error(
        "Kept reply for note \(noteID, privacy: .public) was not removed after use: \(error)")
    }
  }

  /// Removes every reply kept for `noteID`, such as when the Wearer deletes
  /// the Note.
  public func remove(noteID: UUID) throws {
    let folder = folder(of: noteID)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    try FileManager.default.removeItem(at: folder)
  }

  private func folder(of noteID: UUID) -> URL {
    directory.appending(path: noteID.uuidString, directoryHint: .isDirectory)
  }

  private func removeExpired() throws {
    let fileManager = FileManager.default
    let oldest = Date.now.addingTimeInterval(-Self.lifetime)
    for folder in try fileManager.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: [.isDirectoryKey])
    {
      // Replies are filed in a folder per Note; anything else is not one.
      guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
        try fileManager.removeItem(at: folder)
        continue
      }
      let files = try fileManager.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
      for file in files {
        let modified = try file.resourceValues(forKeys: [.contentModificationDateKey])
          .contentModificationDate
        if let modified, modified < oldest { try fileManager.removeItem(at: file) }
      }
      if try fileManager.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty {
        try fileManager.removeItem(at: folder)
      }
    }
  }
}
