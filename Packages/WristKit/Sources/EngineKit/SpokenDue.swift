import Foundation

/// When something is due, read from the words it was said in, in English or
/// Vietnamese. The Apple Engine uses it in place of the on-device model,
/// which gave month 0 or "today" for most days, and filled its context with
/// digits (#123). A day it cannot place is `.ambiguous`, never a guess.
struct SpokenDue: Hashable {
  let date: SpokenDate
  let time: SpokenTime?

  /// The due day `sentence` names: the one after a word such as "by" or
  /// "trước" when there is one, else the first; nil when it names none.
  init?(in sentence: String) {
    // "Thursday's meeting" names Thursday, but is one word to a word boundary.
    let text = sentence.lowercased().precomposedStringWithCanonicalMapping
      .replacing(/['’]s\b/, with: " ")
    let days = Self.days(in: text).sorted { $0.range.lowerBound < $1.range.lowerBound }
    let deadline = days.first {
      text[..<$0.range.lowerBound].firstMatch(of: /\b(?:by|before|until|trước|hạn)(?: the)?\s*$/)
        != nil
    }
    guard let day = deadline ?? days.first else { return nil }
    date = day.date
    time = Self.time(in: text)
  }

  private typealias Day = (range: Range<String.Index>, date: SpokenDate)

  private static let months = [
    "january", "february", "march", "april", "may", "june", "july", "august", "september",
    "october", "november", "december",
  ]
  /// Sunday first, as `NoteSchema.weekdays`: said as a word or as a number.
  private static let vietnameseWeekdays = [
    ["chủ nhật"], ["thứ hai", "thứ 2"], ["thứ ba", "thứ 3"], ["thứ tư", "thứ 4"],
    ["thứ năm", "thứ 5"], ["thứ sáu", "thứ 6"], ["thứ bảy", "thứ 7"],
  ]

  private static func days(in text: String) -> [Day] {
    var days: [Day] = []
    for match in text.matches(of: /\b(?:today|tonight|(?:hôm|sáng|trưa|chiều|tối) nay)\b/) {
      days.append((match.range, .daysAfterRecording(0)))
    }
    for match in text.matches(of: /\b(?:tomorrow|(?:ngày|sáng|trưa|chiều|tối) mai)\b/) {
      days.append((match.range, .daysAfterRecording(1)))
    }
    for match in text.matches(
      of: /\b(next )?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b( next week)?/)
    {
      guard let index = NoteSchema.weekdays.firstIndex(of: String(match.2)) else { continue }
      // "Next Friday" means this week's to some and the week after to others.
      days.append(
        (
          match.range,
          match.1 != nil ? .ambiguous : .weekday(index + 1, weeksAhead: match.3 == nil ? 0 : 1)
        ))
    }
    for match in text.matches(
      of:
        /(\S+ )?\b(chủ nhật|thứ (?:hai|ba|tư|năm|sáu|bảy|[2-7]))\b( tuần (?:sau|tới))?( tuần này)?/)
    {
      let name = String(match.2)
      guard let index = vietnameseWeekdays.firstIndex(where: { $0.contains(name) }) else {
        continue
      }
      // "Thứ hai" and "thứ ba" are also "second" and "third".
      let isOrdinal =
        (name == "thứ hai" || name == "thứ ba") && match.3 == nil && match.4 == nil
        && match.1?.firstMatch(of: /^(?:trước|vào|hôm|đến|tới|sáng|trưa|chiều|tối|hạn) $/) == nil
      guard !isOrdinal else { continue }
      days.append(
        (
          match.2.startIndex..<match.range.upperBound,
          .weekday(index + 1, weeksAhead: match.3 == nil ? 0 : 1)
        ))
    }
    for match in text.matches(
      of: /\b([a-z]+) (\d{1,2})(?:st|nd|rd|th)?\b(?:,? (\d{4})\b)?(?! times)/)
    {
      guard let month = months.firstIndex(of: String(match.1)), let day = Int(match.2) else {
        continue
      }
      days.append(
        (match.range, .date(year: match.3.flatMap { Int($0) }, month: month + 1, day: day)))
    }
    for match in text.matches(of: /\b(\d{1,2})(?:st|nd|rd|th)?(?: of)? ([a-z]+)\b(?:,? (\d{4})\b)?/)
    {
      guard let month = months.firstIndex(of: String(match.2)), let day = Int(match.1) else {
        continue
      }
      days.append(
        (match.range, .date(year: match.3.flatMap { Int($0) }, month: month + 1, day: day)))
    }
    for match in text.matches(
      of: /\b(?:ngày |mùng )?(\d{1,2}) tháng (\d{1,2})\b(?: năm (\d{4})\b)?/)
    {
      guard let day = Int(match.1), let month = Int(match.2) else { continue }
      days.append((match.range, .date(year: match.3.flatMap { Int($0) }, month: month, day: day)))
    }
    for match in text.matches(
      of:
        /\b(?:next (?:week|month)|(?:the )?end of|soon|cuối (?:tuần|tháng|năm)|(?:tuần|tháng) (?:sau|tới))\b/
    )
    where !days.contains(where: { $0.range.overlaps(match.range) }) {
      days.append((match.range, .ambiguous))
    }
    return days
  }

  private static func time(in text: String) -> SpokenTime? {
    if let match = text.firstMatch(of: /\b(\d{1,2})(?::(\d{2}))? ?([ap])\.?m\b/),
      let hour = Int(match.1), (1...12).contains(hour)
    {
      return time(hour % 12 + (match.3 == "p" ? 12 : 0), match.2.flatMap { Int($0) })
    }
    if let match = text.firstMatch(
      of: /\b(\d{1,2}) giờ(?: (\d{1,2})\b| (rưỡi))?(?: phút)?(?: (sáng|trưa|chiều|tối))?/),
      let hour = Int(match.1)
    {
      let isAfternoon = match.4 == "chiều" || match.4 == "tối"
      return time(
        isAfternoon && hour < 12 ? hour + 12 : hour,
        match.3 == nil ? match.2.flatMap { Int($0) } : 30)
    }
    return nil
  }

  private static func time(_ hour: Int, _ minute: Int?) -> SpokenTime? {
    guard (0...23).contains(hour), (0...59).contains(minute ?? 0) else { return nil }
    return SpokenTime(hour: hour, minute: minute ?? 0)
  }
}
