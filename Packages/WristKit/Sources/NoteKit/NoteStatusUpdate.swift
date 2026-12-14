import Foundation

/// Where a Note that is not ready yet has got to, as the iPhone tells the
/// Watch. A ready Note arrives as a `NoteSummary` instead.
public struct NoteStatusUpdate: Codable, Hashable, Sendable, Identifiable {
  public var noteID: UUID
  public var recordedAt: Date
  public var status: NoteStatus
  public var isPartial: Bool

  public var id: UUID { noteID }

  public init(noteID: UUID, recordedAt: Date, status: NoteStatus, isPartial: Bool) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.status = status
    self.isPartial = isPartial
  }
}

/// The Notes on the Watch that are queued, processing or failed, kept as one
/// JSON file so a relaunch does not hide a failure. A Note leaves it when its
/// summary arrives or the Wearer deletes it.
public struct NoteStatusStore: Sendable {
  public let file: URL

  public init(file: URL) {
    self.file = file
  }

  public static func applicationSupport() throws -> NoteStatusStore {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return NoteStatusStore(file: folder.appending(path: "Statuses.json"))
  }

  /// Notes still on their way, newest first.
  public func all() throws -> [NoteStatusUpdate] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      return []
    }
    return try JSONDecoder().decode([NoteStatusUpdate].self, from: Data(contentsOf: file))
      .sorted { $0.recordedAt > $1.recordedAt }
  }

  /// Records the latest status of a Note. A ready Note has nothing left to show.
  public func apply(_ update: NoteStatusUpdate) throws {
    var updates = try all().filter { $0.noteID != update.noteID }
    if update.status != .ready { updates.append(update) }
    try write(updates)
  }

  public func remove(noteID: UUID) throws {
    try write(try all().filter { $0.noteID != noteID })
  }

  private func write(_ updates: [NoteStatusUpdate]) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(updates).write(to: file, options: .atomic)
  }
}
