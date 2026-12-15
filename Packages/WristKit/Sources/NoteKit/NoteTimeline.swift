import Foundation

/// The Notes of one local day, newest first.
public struct NoteDay: Identifiable {
  /// The start of the day in the calendar's time zone.
  public let start: Date
  public let notes: [Note]

  public var id: Date { start }
}

/// The Notes of one Series, newest first.
public struct SeriesGroup: Identifiable {
  public let series: Series
  public let notes: [Note]

  public var id: UUID { series.id }
}

/// How the iPhone home lays Notes out: by local day, or by Series.
public enum NoteTimeline {
  /// The Notes grouped by the day their Recording started in the calendar's time
  /// zone, the latest day first.
  public static func days(of notes: [Note], calendar: Calendar = .current) -> [NoteDay] {
    Dictionary(grouping: notes) { calendar.startOfDay(for: $0.recordedAt) }
      .map { NoteDay(start: $0.key, notes: $0.value.sorted { $0.recordedAt > $1.recordedAt }) }
      .sorted { $0.start > $1.start }
  }

  /// The Notes that belong to a Series, grouped by Series: the Series with the
  /// newest Note first. Notes of no Series are left out.
  public static func series(of notes: [Note]) -> [SeriesGroup] {
    Dictionary(grouping: notes.filter { $0.series != nil }) { $0.series?.id }
      .values
      .compactMap { members in
        guard let series = members.first?.series else { return nil }
        return SeriesGroup(series: series, notes: members.sorted { $0.recordedAt > $1.recordedAt })
      }
      .sorted {
        ($0.notes.first?.recordedAt ?? .distantPast) > ($1.notes.first?.recordedAt ?? .distantPast)
      }
  }
}
