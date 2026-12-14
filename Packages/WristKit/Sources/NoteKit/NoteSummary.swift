import Foundation

/// The part of a ready Note the Watch shows: what the iPhone sends it once the
/// Note is stored. The Watch never reads the iPhone's store (ADR-0005).
public struct NoteSummary: Codable, Hashable, Sendable, Identifiable {
  public var noteID: UUID
  public var recordedAt: Date
  public var title: String
  public var oneLiner: String
  public var mode: Mode
  /// The Recording was cut short, so the Note covers only part of it.
  public var isPartial: Bool
  public var items: [ItemContent]

  public var id: UUID { noteID }

  public init(
    noteID: UUID,
    recordedAt: Date,
    title: String,
    oneLiner: String,
    mode: Mode,
    isPartial: Bool,
    items: [ItemContent]
  ) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.isPartial = isPartial
    self.items = items
  }
}

/// The Watch's Notes, kept as one JSON file. Every Note the iPhone sent stays
/// until the Wearer deletes it.
public struct NoteSummaryStore: Sendable {
  public let file: URL

  public init(file: URL) {
    self.file = file
  }

  /// The store in the app's Application Support folder.
  public static func applicationSupport() throws -> NoteSummaryStore {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return NoteSummaryStore(file: folder.appending(path: "Notes.json"))
  }

  /// The `limit` most recently recorded Notes, newest first.
  public func recent(_ limit: Int) throws -> [NoteSummary] {
    Array(try all().prefix(limit))
  }

  /// Adds a Note, replacing an earlier copy of the same Note.
  public func save(_ summary: NoteSummary) throws {
    var notes = try all().filter { $0.noteID != summary.noteID }
    notes.append(summary)
    try write(notes)
  }

  public func delete(noteID: UUID) throws {
    try write(try all().filter { $0.noteID != noteID })
  }

  private func all() throws -> [NoteSummary] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      return []
    }
    return try JSONDecoder().decode([NoteSummary].self, from: Data(contentsOf: file))
      .sorted { $0.recordedAt > $1.recordedAt }
  }

  private func write(_ notes: [NoteSummary]) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(notes).write(to: file, options: .atomic)
  }
}
