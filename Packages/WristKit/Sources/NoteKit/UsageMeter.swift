import Foundation

/// The monthly usage meter: what the Wearer's OpenAI key spent, from each
/// Note's own usage. A Note counts in the calendar month its Engine run
/// finished.
public enum UsageMeter {
  public static func usage(
    of notes: some Sequence<Note>,
    inMonthOf date: Date,
    calendar: Calendar = .current
  ) -> Usage {
    guard let month = calendar.dateInterval(of: .month, for: date) else { return .none }
    return notes.reduce(Usage.none) { total, note in
      guard let processedAt = note.processedAt, processedAt >= month.start, processedAt < month.end
      else { return total }
      return total.adding(note.usage)
    }
  }
}

extension Usage {
  public var audioMinutes: Double { audioSeconds / 60 }
}
