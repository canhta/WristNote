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
        note.title.isEmpty ? "Untitled Note" : note.title, note.oneLiner,
        "Recorded \(when)",
      ].filter { !$0.isEmpty }
    ]
    if !note.flaggedMarks.isEmpty {
      blocks.append(["Flagged"] + note.flaggedMarks.map { "• \($0.summary)" })
    }
    for kind in ItemKind.allCases {
      let items = note.items.filter { $0.kind == kind }
      if items.isEmpty { continue }
      blocks.append(
        [kind.heading]
          + items.map { item in
            let due = item.due.map {
              " (due \($0.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated).month(.abbreviated).day())))"
            }
            return "• \(item.text)\(due ?? "")"
          })
    }
    return blocks.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
  }
}
