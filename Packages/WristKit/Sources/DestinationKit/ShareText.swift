import Foundation
import NoteKit

/// What of a Note the Wearer shares, copies or has sent.
public enum ShareContent: String, CaseIterable, Hashable, Sendable {
  case note
  case transcript
  case noteAndTranscript

  /// What sharing gives where nothing is chosen: the Note, or the transcript
  /// of a Note that is nothing else.
  public static func standard(for note: Note) -> ShareContent {
    note.isTranscriptOnly ? .transcript : .note
  }
}

/// A Note as formatted text for the share sheet: the Share Destination's
/// adapter. The Wearer taps Share, so it hands the text to the system instead
/// of delivering by itself.
public enum ShareText {
  /// What the Wearer chose of `note`; the transcript is every Segment in the
  /// order it was said, a paragraph each.
  public static func format(
    _ note: Note, _ content: ShareContent, locale: Locale = .current,
    timeZone: TimeZone = .current
  ) -> String {
    format(Delivery(note), content, locale: locale, timeZone: timeZone)
  }

  /// The same of a Note on its way to a Destination.
  public static func format(
    _ delivery: Delivery, _ content: ShareContent, locale: Locale = .current,
    timeZone: TimeZone = .current
  ) -> String {
    let blocks =
      switch content {
      case .note: [format(delivery, locale: locale, timeZone: timeZone)]
      case .transcript:
        [
          [title(of: delivery, locale), recorded(delivery, locale, timeZone)]
            .joined(separator: "\n")
        ] + delivery.transcript
      case .noteAndTranscript:
        [
          format(delivery, locale: locale, timeZone: timeZone),
          localized("Transcript", table: "Destinations", in: locale),
        ] + delivery.transcript
      }
    return blocks.joined(separator: "\n\n")
  }

  private static func title(of note: Delivery, _ locale: Locale) -> String {
    note.title.isEmpty
      ? localized("Untitled Note", table: "Destinations", in: locale) : note.title
  }

  private static func recorded(_ note: Delivery, _ locale: Locale, _ timeZone: TimeZone) -> String {
    let when = note.recordedAt.formatted(
      Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, timeZone: timeZone)
        .weekday(.abbreviated))
    return localized("Recorded \(when)", table: "Destinations", in: locale)
  }

  public static func format(
    _ note: Delivery, locale: Locale = .current, timeZone: TimeZone = .current
  ) -> String {
    var blocks = [
      [title(of: note, locale), note.oneLiner, recorded(note, locale, timeZone)]
        .filter { !$0.isEmpty }
    ]
    if !note.flaggedMarks.isEmpty {
      blocks.append(
        [localized("Flagged", table: "Destinations", in: locale)]
          + note.flaggedMarks.map { "• \($0.summary)" })
    }
    let day = Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated)
      .month(.abbreviated).day()
    for kind in ItemKind.allCases {
      let items = note.items.filter { $0.kind == kind }
      if items.isEmpty { continue }
      blocks.append(
        [kind.heading(in: locale)]
          + items.map { item in
            kind.isToDo
              ? checklistLine(item, day: day, locale: locale)
              : "• \(item.text)"
                + (item.due.map {
                  " " + localized("— due \($0.formatted(day))", table: "Destinations", in: locale)
                } ?? "")
          })
    }
    return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
  }

  /// A to-do as a Markdown checklist line, ticked when done, with its due day
  /// (and time) and its details indented under it.
  private static func checklistLine(
    _ item: ItemContent, day: Date.FormatStyle, locale: Locale
  ) -> String {
    let due = item.due.map { due in
      let when =
        item.dueHasTime
        ? due.formatted(day.hour().minute())
        : due.formatted(day)
      return " " + localized("— due \(when)", table: "Destinations", in: locale)
    }
    let details = item.details
      .split(whereSeparator: \.isNewline)
      .map { "\n  \($0)" }
      .joined()
    return "- [\(item.isDone ? "x" : " ")] \(item.toDoTitle)\(due ?? "")\(details)"
  }
}
