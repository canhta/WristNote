import Foundation
import SwiftData

/// All Notes whose Recordings overlapped the same recurring calendar event.
/// CloudKit-compatible (ADR-0005): defaults on every attribute, no unique
/// constraints, optional relationships.
@Model
public final class Series {
  public var id = UUID()
  /// The identifier every occurrence of the recurring event shares; the
  /// pipeline looks a Series up by it.
  public var eventID = ""
  /// The event's title when the first Note joined.
  public var title = ""
  /// The raw value of the Template every Note of this Series is written
  /// with, unless one is chosen for the Note itself; empty for none.
  public var templateIDName = ""
  public var notes: [Note]? = []

  public init(eventID: String, title: String) {
    self.eventID = eventID
    self.title = title
  }

  /// The Template this Series' Notes are written with; nil when it has none.
  public var defaultTemplate: TemplateID? {
    get { templateIDName.isEmpty ? nil : TemplateID(templateIDName) }
    set { templateIDName = newValue?.rawValue ?? "" }
  }

  /// The Series' Notes, newest first.
  public var orderedNotes: [Note] {
    (notes ?? []).sorted { $0.recordedAt > $1.recordedAt }
  }
}

/// The calendar event a Recording overlapped, as the Note keeps it.
public struct CalendarContext: Codable, Hashable, Sendable {
  public var title: String
  /// Everyone invited besides the Wearer, in the event's order.
  public var attendees: [String]

  public init(title: String, attendees: [String]) {
    self.title = title
    self.attendees = attendees
  }
}
