import Foundation

/// A Note as the Watch holds it: the part the Watch shows, which the iPhone sends once the Note
/// is stored, and a bare one (no title, no Items) with each status the Note
/// reaches before that. The Watch never reads the iPhone's store (ADR-0005).
public struct WatchNote: Codable, Hashable, Sendable, Identifiable {
  public var noteID: UUID
  public var recordedAt: Date
  public var title: String
  public var oneLiner: String
  public var mode: Mode
  /// The Recording was cut short, so the Note covers only part of it.
  public var isPartial: Bool
  /// Nothing was heard in the Recording (`Note.heardNothing`).
  public var heardNothing: Bool
  public var items: [ItemContent]
  /// The Wearer's flagged Marks, in the order they were placed.
  public var flaggedMarks: [FlaggedMark]
  public var status: NoteStatus
  /// Where the Wearer's deliveries from the Watch ended up, such as Add to
  /// Reminders, one per Destination: the iPhone's newest `DeliveryResult`.
  /// The iPhone sends none with a Note.
  public var deliveries: [DeliveryResult]

  public var id: UUID { noteID }

  public init(
    noteID: UUID,
    recordedAt: Date,
    title: String,
    oneLiner: String,
    mode: Mode,
    isPartial: Bool = false,
    heardNothing: Bool = false,
    items: [ItemContent],
    flaggedMarks: [FlaggedMark] = [],
    status: NoteStatus = .ready,
    deliveries: [DeliveryResult] = []
  ) {
    self.noteID = noteID
    self.recordedAt = recordedAt
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.isPartial = isPartial
    self.heardNothing = heardNothing
    self.items = items
    self.flaggedMarks = flaggedMarks
    self.status = status
    self.deliveries = deliveries
  }
}

/// The Watch's Notes, kept as one JSON file. Every Note the iPhone sent stays
/// until the Wearer deletes it.
public struct WatchNoteStore: Sendable {
  public let file: URL

  public init(file: URL) {
    self.file = file
  }

  /// The store in the app's Application Support folder.
  public static func applicationSupport() throws -> WatchNoteStore {
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return WatchNoteStore(file: folder.appending(path: "Notes.json"))
  }

  /// The `limit` most recently recorded Notes, newest first.
  public func recent(_ limit: Int) throws -> [WatchNote] {
    Array(try all().prefix(limit))
  }

  /// Adds a Note, replacing an earlier copy of the same Note, which passes
  /// on its delivery results. A status that arrives late never replaces a
  /// ready Note.
  public func save(_ summary: WatchNote) throws {
    let stored = try all()
    if summary.status != .ready,
      stored.contains(where: { $0.noteID == summary.noteID && $0.status == .ready })
    {
      return
    }
    var summary = summary
    if let earlier = stored.first(where: { $0.noteID == summary.noteID }) {
      summary.deliveries = earlier.deliveries
    }
    var notes = stored.filter { $0.noteID != summary.noteID }
    notes.append(summary)
    try write(notes)
  }

  /// Keeps what the iPhone says about a delivery the Wearer asked for with
  /// its Note, replacing the earlier result for the same Destination. A
  /// result for a Note the Watch does not hold is dropped.
  public func record(_ result: DeliveryResult) throws {
    var notes = try all()
    guard let index = notes.firstIndex(where: { $0.noteID == result.noteID }) else { return }
    notes[index].deliveries.removeAll { $0.destination == result.destination }
    notes[index].deliveries.append(result)
    try write(notes)
  }

  public func delete(noteID: UUID) throws {
    try write(try all().filter { $0.noteID != noteID })
  }

  private func all() throws -> [WatchNote] {
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      return []
    }
    return try JSONDecoder().decode([WatchNote].self, from: Data(contentsOf: file))
      .sorted { $0.recordedAt > $1.recordedAt }
  }

  private func write(_ notes: [WatchNote]) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(notes).write(to: file, options: .atomic)
  }
}
