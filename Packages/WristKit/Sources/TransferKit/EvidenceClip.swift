import Foundation

/// Which Item's Evidence a clip replays. The iPhone sends each ready Note's
/// Evidence clips to the Watch by file transfer, because the Watch keeps no
/// Recording audio once the iPhone has it.
public struct EvidenceClipKey: Hashable, Sendable {
  public let noteID: UUID
  /// The Item's position in the Note, as in `NoteSummary.items`.
  public let item: Int

  public init(noteID: UUID, item: Int) {
    self.noteID = noteID
    self.item = item
  }

  private enum Field {
    static let noteID = "evidenceNoteID"
    static let item = "evidenceItem"
    static let expired = "evidenceExpired"
  }

  /// The label a clip carries in its file transfer. Its fields differ from
  /// a Chunk's, so neither is read as the other.
  public var transferMetadata: [String: Any] {
    [Field.noteID: noteID.uuidString, Field.item: item]
  }

  /// The clip a transferred file is; nil when it is not a clip.
  public init?(transferMetadata dictionary: [String: Any]?) {
    guard let text = dictionary?[Field.noteID] as? String,
      let noteID = UUID(uuidString: text),
      let item = dictionary?[Field.item] as? Int
    else { return nil }
    self.init(noteID: noteID, item: item)
  }

  /// The iPhone's message that a Note's Recording audio is deleted, so the
  /// Watch deletes its clips too: Evidence replays only while the audio exists.
  public static func expiryUserInfo(noteID: UUID) -> [String: Any] {
    [Field.expired: noteID.uuidString]
  }

  /// The Note whose audio a received dictionary says is gone; nil when it says none.
  public static func expiry(in userInfo: [String: Any]) -> UUID? {
    guard let text = userInfo[Field.expired] as? String else { return nil }
    return UUID(uuidString: text)
  }
}

/// The Watch's Evidence clips, one folder per Note
/// (`<directory>/<noteID>/<item>.m4a`). A Note whose audio is gone, or that
/// the Wearer deleted, leaves an empty marker (`<directory>/<noteID>.expired`)
/// so a clip still in transfer is discarded when it lands.
public struct EvidenceClipStore: Sendable {
  public let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// The store in the app's Application Support folder.
  public static func applicationSupport() throws -> EvidenceClipStore {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return EvidenceClipStore(directory: folder.appending(path: "Evidence"))
  }

  /// Moves a received clip into the store, replacing an earlier copy. Call it
  /// before the session delegate returns: the system deletes the file then.
  public func save(moving file: URL, as key: EvidenceClipKey) throws {
    if FileManager.default.fileExists(atPath: marker(of: key.noteID).path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: file)
      return
    }
    let destination = location(of: key)
    try FileManager.default.createDirectory(
      at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
      try FileManager.default.removeItem(at: destination)
    }
    try FileManager.default.moveItem(at: file, to: destination)
  }

  /// The clip for an Item, or nil when there is none.
  public func clip(for key: EvidenceClipKey) -> URL? {
    let url = location(of: key)
    return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
  }

  /// Deletes every clip of a Note, and any that arrive for it later.
  public func expire(noteID: UUID) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data().write(to: marker(of: noteID))
    let folder = directory.appending(path: noteID.uuidString, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      return
    }
    try FileManager.default.removeItem(at: folder)
  }

  private func marker(of noteID: UUID) -> URL {
    directory.appending(path: "\(noteID.uuidString).expired")
  }

  private func location(of key: EvidenceClipKey) -> URL {
    directory.appending(path: key.noteID.uuidString, directoryHint: .isDirectory)
      .appending(path: "\(key.item).m4a")
  }
}
