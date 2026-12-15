import Foundation

/// What names a clip in a `ClipStore`: the folder it belongs to (a Note, or
/// a Question) and its file in that folder (an Item, or a Segment).
public protocol ClipKey: Sendable {
  var folderID: UUID { get }
  var fileIndex: Int { get }
}

extension EvidenceClipKey: ClipKey {
  public var folderID: UUID { noteID }
  public var fileIndex: Int { item }
}

extension AnswerClipMetadata: ClipKey {
  public var folderID: UUID { questionID }
  public var fileIndex: Int { segmentID }
}

/// The audio clips the Watch keeps, one folder per Note (Evidence clips by
/// Item) or per Question (answer clips by Segment):
/// `<directory>/<folderID>/<fileIndex>.m4a`. An expired folder leaves an
/// empty marker (`<directory>/<folderID>.expired`) so a clip still in
/// transfer is discarded when it lands.
public struct ClipStore: Sendable {
  public let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// A store in the app's Application Support folder, under `name`.
  public static func applicationSupport(_ name: String) throws -> ClipStore {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return ClipStore(directory: folder.appending(path: name, directoryHint: .isDirectory))
  }

  /// Moves a received clip into the store, replacing an earlier copy, or
  /// deletes it when its folder has expired. Call it before the session
  /// delegate returns: the system deletes the file then.
  public func save(moving file: URL, as key: some ClipKey) throws {
    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: marker(of: key.folderID).path(percentEncoded: false)) {
      try fileManager.removeItem(at: file)
      return
    }
    let destination = location(of: key)
    try fileManager.createDirectory(
      at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
      try fileManager.removeItem(at: destination)
    }
    try fileManager.moveItem(at: file, to: destination)
  }

  /// The clip with this key, or nil when it has not arrived.
  public func clip(for key: some ClipKey) -> URL? {
    let url = location(of: key)
    return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
  }

  /// Deletes every clip in a folder, and any that arrive for it later.
  public func expire(folder folderID: UUID) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data().write(to: marker(of: folderID))
    let folder = directory.appending(path: folderID.uuidString, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    try FileManager.default.removeItem(at: folder)
  }

  /// Deletes every clip, such as answers once the Wearer moves on.
  public func removeAll() throws {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
      return
    }
    try FileManager.default.removeItem(at: directory)
  }

  private func marker(of folderID: UUID) -> URL {
    directory.appending(path: "\(folderID.uuidString).expired")
  }

  private func location(of key: some ClipKey) -> URL {
    directory.appending(path: key.folderID.uuidString, directoryHint: .isDirectory)
      .appending(path: "\(key.fileIndex).m4a")
  }
}
