import Foundation

/// The monthly usage meter: what the Wearer's OpenAI key spent. A Note counts
/// in the calendar month its Engine run finished, a Question in the month it
/// was asked.
public enum UsageMeter {
  public static func usage(
    of notes: some Sequence<Note>,
    questions: some Sequence<QuestionUsage>,
    inMonthOf date: Date,
    calendar: Calendar = .current
  ) -> Usage {
    guard let month = calendar.dateInterval(of: .month, for: date) else { return .none }
    let fromNotes = notes.reduce(Usage.none) { total, note in
      guard let processedAt = note.processedAt, month.holds(processedAt) else { return total }
      return total.adding(note.usage)
    }
    return questions.reduce(fromNotes) { total, question in
      month.holds(question.askedAt) ? total.adding(question.usage) : total
    }
  }
}

extension DateInterval {
  /// Whether `date` is at or after the start and before the end: the month
  /// that begins at midnight does not also own the midnight that ends it.
  fileprivate func holds(_ date: Date) -> Bool { date >= start && date < end }
}

extension Usage {
  public var audioMinutes: Double { audioSeconds / 60 }
}
