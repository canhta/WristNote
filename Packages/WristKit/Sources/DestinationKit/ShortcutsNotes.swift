import Foundation
import NoteKit
import SwiftData

/// A ready Note as a Shortcuts action returns it.
public struct ShortcutNote: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let recordedAt: Date
  public let title: String
  public let oneLiner: String
  public let mode: Mode
  public let seriesTitle: String?
  public let items: [ItemContent]
  public let flaggedMarks: [FlaggedMark]
  /// The Note as readable text, or its transcript when it is nothing else.
  public let text: String
}

/// A Series the Wearer can choose in a Shortcuts action.
public struct SeriesChoice: Hashable, Sendable, Identifiable {
  public let id: UUID
  public let title: String

  public init(id: UUID, title: String) {
    self.id = id
    self.title = title
  }
}

/// The Shortcuts Destination's adapter: it reads the Notes Shortcuts actions
/// return. Shortcuts asks for Notes instead of being sent them, so it is not a
/// `Destination`. Only ready Notes are returned. A store that cannot be read
/// throws, so the Shortcuts action fails instead of returning nothing.
@ModelActor
public actor ShortcutsNotes {
  /// The newest ready Note.
  public func latest() throws -> ShortcutNote? {
    try recent(limit: 1).first
  }

  /// The ready Notes of a Series, newest first.
  public func notes(inSeries seriesID: UUID) throws -> [ShortcutNote] {
    try readyNotes(#Predicate { $0.series?.id == seriesID })
  }

  /// The ready Notes with these IDs.
  public func notes(ids: [UUID]) throws -> [ShortcutNote] {
    try readyNotes(#Predicate { ids.contains($0.id) })
  }

  /// The newest ready Notes, newest first.
  public func recent(limit: Int) throws -> [ShortcutNote] {
    Array(try readyNotes().prefix(limit))
  }

  public func allSeries() throws -> [SeriesChoice] {
    try modelContext.fetch(FetchDescriptor<Series>())
      .map { SeriesChoice(id: $0.id, title: $0.title) }
      .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
  }

  private func readyNotes(_ predicate: Predicate<Note>? = nil) throws -> [ShortcutNote] {
    let ready = NoteStatus.ready.rawValue
    let descriptor = FetchDescriptor<Note>(
      predicate: predicate, sortBy: [SortDescriptor(\.recordedAt, order: .reverse)])
    return try modelContext.fetch(descriptor).filter { $0.statusName == ready }.map(
      ShortcutNote.init)
  }
}

extension ShortcutNote {
  fileprivate init(_ note: Note) {
    let delivery = Delivery(note)
    self.init(
      id: note.id, recordedAt: note.recordedAt, title: note.title, oneLiner: note.oneLiner,
      mode: note.mode, seriesTitle: note.series?.title, items: delivery.items,
      flaggedMarks: delivery.flaggedMarks,
      text: ShareText.format(note, .standard(for: note)))
  }
}
