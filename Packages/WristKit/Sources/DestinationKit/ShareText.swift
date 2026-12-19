import Foundation
import NoteKit

/// A Note as formatted text for the share sheet: the Share Destination's
/// adapter. The Wearer taps Share, so it hands the text to the system instead
/// of delivering by itself.
public enum ShareText {
  public static func format(
    _ note: Delivery, locale: Locale = .current, timeZone: TimeZone = .current
  ) -> String {
    let when = note.recordedAt.formatted(
      Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, timeZone: timeZone)
        .weekday(.abbreviated))
    var blocks = [
      [
        note.title.isEmpty
          ? localized("Untitled Note", table: "Destinations", in: locale) : note.title,
        note.oneLiner, localized("Recorded \(when)", table: "Destinations", in: locale),
      ].filter { !$0.isEmpty }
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
