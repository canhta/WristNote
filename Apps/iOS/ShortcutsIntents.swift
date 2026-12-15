import AppIntents
import CoreTransferable
import DestinationKit
import Foundation
import NoteKit

/// A ready Note as Shortcuts holds it: its fields for automations, and its
/// text when a shortcut treats it as text.
struct NoteEntity: AppEntity, Transferable {
  static let typeDisplayRepresentation = TypeDisplayRepresentation(
    name: LocalizedStringResource("Note"))
  static let defaultQuery = NoteEntityQuery()

  let id: UUID

  @Property(title: "Title") var title: String
  @Property(title: "Summary") var summary: String
  @Property(title: "Recorded") var recordedAt: Date
  @Property(title: "Mode") var mode: String
  @Property(title: "Series") var seriesTitle: String?
  @Property(title: "Commitments") var commitments: [String]
  @Property(title: "Text") var text: String

  var displayRepresentation: DisplayRepresentation {
    let name = title.isEmpty ? String(localized: "Untitled Note") : title
    return DisplayRepresentation(title: "\(name)", subtitle: "\(summary)")
  }

  static var transferRepresentation: some TransferRepresentation {
    ProxyRepresentation(exporting: \.text)
  }

  init(_ note: ShortcutNote) {
    id = note.id
    title = note.title
    summary = note.oneLiner
    recordedAt = note.recordedAt
    mode = note.mode.rawValue
    seriesTitle = note.seriesTitle
    commitments = note.items.filter { $0.kind == .commitment }.map(\.text)
    text = note.text
  }
}

struct NoteEntityQuery: EntityQuery {
  func entities(for identifiers: [UUID]) async throws -> [NoteEntity] {
    try await ShortcutsStore.notes().notes(ids: identifiers).map(NoteEntity.init)
  }

  func suggestedEntities() async throws -> [NoteEntity] {
    try await ShortcutsStore.notes().recent(limit: 10).map(NoteEntity.init)
  }
}

/// A Series the Wearer can pick in a Shortcuts action.
struct SeriesEntity: AppEntity {
  static let typeDisplayRepresentation = TypeDisplayRepresentation(
    name: LocalizedStringResource("Series"))
  static let defaultQuery = SeriesEntityQuery()

  let id: UUID
  let title: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(title)")
  }
}

struct SeriesEntityQuery: EntityQuery {
  func entities(for identifiers: [UUID]) async throws -> [SeriesEntity] {
    try await suggestedEntities().filter { identifiers.contains($0.id) }
  }

  func suggestedEntities() async throws -> [SeriesEntity] {
    try await ShortcutsStore.notes().allSeries().map { SeriesEntity(id: $0.id, title: $0.title) }
  }
}

/// Returns the newest ready Note. It runs in the background: the app does
/// not open.
struct GetLatestNoteIntent: AppIntent {
  static let title = LocalizedStringResource("Get Latest Note")
  static let description = IntentDescription("Returns your newest Note.")
  static let supportedModes: IntentModes = .background

  func perform() async throws -> some ReturnsValue<NoteEntity> {
    guard let note = try await ShortcutsStore.notes().latest() else {
      throw ShortcutsError.noNote
    }
    return .result(value: NoteEntity(note))
  }
}

/// Returns the ready Notes of a Series, newest first. It runs in the
/// background: the app does not open.
struct GetNotesInSeriesIntent: AppIntent {
  static let title = LocalizedStringResource("Get Notes in Series")
  static let description = IntentDescription("Returns the Notes of a Series, newest first.")
  static let supportedModes: IntentModes = .background

  @Parameter(title: "Series")
  var series: SeriesEntity

  func perform() async throws -> some ReturnsValue<[NoteEntity]> {
    .result(
      value: try await ShortcutsStore.notes().notes(inSeries: series.id).map(NoteEntity.init))
  }
}

enum ShortcutsError: Error, CustomLocalizedStringResourceConvertible {
  case noNote
  case storeUnavailable

  var localizedStringResource: LocalizedStringResource {
    switch self {
    case .noNote: LocalizedStringResource("You have no Notes yet.")
    case .storeUnavailable: LocalizedStringResource("WristNote could not open its Notes.")
    }
  }
}

enum ShortcutsStore {
  static func notes() throws -> ShortcutsNotes {
    guard case .success(let container) = PhoneStore.container else {
      throw ShortcutsError.storeUnavailable
    }
    return ShortcutsNotes(modelContainer: container)
  }
}
