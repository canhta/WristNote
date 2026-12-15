import Foundation
import NoteKit

/// The Note shape an extraction model must return, as a strict JSON schema
/// for structured output, and its decoding into a `NoteDraft`. The
/// instructions live in the configured note-extraction `Prompt`.
enum NoteSchema {
  /// The transcript and its context as the model reads it.
  static func userMessage(segments: [Segment], input: EngineInput) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = input.timeZone
    let day = input.recordedAt.formatted(
      Date.VerbatimFormatStyle(
        format:
          "\(weekday: .wide), \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: input.timeZone,
        calendar: calendar
      ))
    let transcript = segments.map { "[\($0.id)] \($0.text)" }.joined(separator: "\n")
    let header =
      [
        "Recording date: \(day) (time zone \(input.timeZone.identifier))",
        "Mode chosen by the Wearer: \(input.mode.rawValue)",
      ]
      + (input.noteLanguage.promptName.map { ["Note language: \($0)"] } ?? [])
      + [
        ("Wearer's name", input.wearerName), ("Wearer's role", input.wearerRole),
        ("Calendar event", TranscriptionKeywords.sanitised(input.eventTitle) ?? ""),
      ]
      .filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }
    return """
      \(header.joined(separator: "\n"))
      \(marksSection(input.marks))
      Transcript Segments:
      \(transcript)
      """
  }

  /// The Marks the Wearer placed, each with the Segments said around it; empty
  /// when there are none.
  private static func marksSection(_ marks: [MarkContext]) -> String {
    guard !marks.isEmpty else { return "" }
    let lines = marks.map { mark in
      let seconds = mark.milliseconds / 1000
      let time = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
      let ids = mark.segmentIDs.map(String.init).joined(separator: ", ")
      return "Mark \(mark.index) at \(time): Segments \(ids)"
    }
    return "\nMarks the Wearer placed:\n" + lines.joined(separator: "\n") + "\n"
  }

  /// Weekday names as the schema spells them, Sunday first, so a name's
  /// index plus one is its `Calendar` weekday number.
  static let weekdays = [
    "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
  ]

  /// The Wearer guidance block a prompt that takes a Template ends with:
  /// the Template's instructions and sections, between delimiters the
  /// Wearer's text cannot close (ADR-0012). Empty for Default, which writes
  /// the Note as it is without Templates.
  static func guidance(_ template: Template) -> String {
    let template = template.limited()
    guard !template.instructions.isEmpty || !template.sections.isEmpty else { return "" }
    var lines = ["<wearer_guidance>"]
    if !template.instructions.isEmpty {
      lines += ["Instructions:", inert(template.instructions)]
    }
    if !template.sections.isEmpty {
      lines.append("Sections:")
      for (index, section) in template.sections.enumerated() {
        let focus = section.focus.isEmpty ? "" : ": \(inert(section.focus))"
        lines.append("\(index + 1). \(inert(section.heading))\(focus)")
      }
    }
    lines.append("</wearer_guidance>")
    return lines.joined(separator: "\n")
  }

  /// The Wearer's text with nothing left that could open or close a tag:
  /// angle brackets (literal, full-width or entity-encoded) become `‹` and
  /// `›`, and the block's own tag name is taken out. It repeats until the
  /// text stops changing, so a tag nested inside another cannot reassemble.
  private static func inert(_ text: String) -> String {
    var text = text
    while true {
      let next = neutralised(text)
      if next == text { return text }
      text = next
    }
  }

  private static func neutralised(_ text: String) -> String {
    let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
    return
      text
      .replacingOccurrences(of: "&(lt|#0*60|#x0*3c);?", with: "‹", options: options)
      .replacingOccurrences(of: "&(gt|#0*62|#x0*3e);?", with: "›", options: options)
      .replacingOccurrences(of: "[<＜]", with: "‹", options: options)
      .replacingOccurrences(of: "[>＞]", with: "›", options: options)
      .replacingOccurrences(of: "wearer_guidance", with: "", options: options)
  }

  static func jsonSchema(withSections: Bool) -> [String: Any] {
    let nullableString: [String: Any] = ["type": ["string", "null"]]
    let nullableInteger: [String: Any] = ["type": ["integer", "null"]]
    let owner: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": ["me", "others", "named", "unknown"]],
        "name": nullableString,
      ],
      "required": ["kind", "name"],
      "additionalProperties": false,
    ]
    let due: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": [
          "type": "string",
          "enum": ["none", "date", "daysAfterRecording", "weekday", "ambiguous"],
        ],
        "year": nullableInteger,
        "month": nullableInteger,
        "day": nullableInteger,
        "days": nullableInteger,
        "weekday": ["type": ["string", "null"], "enum": weekdays + [NSNull()]],
        "weeksAhead": nullableInteger,
      ],
      "required": ["kind", "year", "month", "day", "days", "weekday", "weeksAhead"],
      "additionalProperties": false,
    ]
    let item: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": ItemKind.allCases.map(\.rawValue)],
        "text": ["type": "string"],
        "wristText": ["type": "string"],
        "owner": owner,
        "due": due,
        "confidence": ["type": "number"],
        "segmentIDs": ["type": "array", "items": ["type": "integer"]],
        "quote": ["type": "string"],
      ],
      "required": [
        "kind", "text", "wristText", "owner", "due", "confidence", "segmentIDs", "quote",
      ],
      "additionalProperties": false,
    ]
    let flag: [String: Any] = [
      "type": "object",
      "properties": [
        "mark": ["type": "integer"],
        "summary": ["type": "string"],
      ],
      "required": ["mark", "summary"],
      "additionalProperties": false,
    ]
    var properties: [String: Any] = [
      "title": ["type": "string"],
      "oneLiner": ["type": "string"],
      "mode": ["type": "string", "enum": ["memo", "meeting", "lecture"]],
      "items": ["type": "array", "items": item],
      "flags": ["type": "array", "items": flag],
    ]
    var required = ["title", "oneLiner", "mode", "items", "flags"]
    if withSections {
      properties["sections"] = [
        "type": "array",
        "items": [
          "type": "object",
          "properties": ["heading": ["type": "string"], "text": ["type": "string"]],
          "required": ["heading", "text"],
          "additionalProperties": false,
        ] as [String: Any],
      ]
      required.append("sections")
    }
    return [
      "type": "object",
      "properties": properties,
      "required": required,
      "additionalProperties": false,
    ]
  }

  /// The model's reply under `jsonSchema`.
  struct Note: Decodable {
    struct Owner: Decodable {
      let kind: String
      let name: String?
    }
    struct Due: Decodable {
      let kind: String
      let year: Int?
      let month: Int?
      let day: Int?
      let days: Int?
      let weekday: String?
      let weeksAhead: Int?
    }
    struct Item: Decodable {
      let kind: ItemKind
      let text: String
      let wristText: String
      let owner: Owner
      let due: Due
      let confidence: Double
      let segmentIDs: [Int]
      let quote: String
    }
    struct Flag: Decodable {
      let mark: Int
      let summary: String
    }
    struct Section: Decodable {
      let heading: String
      let text: String
    }
    let title: String
    let oneLiner: String
    let mode: Mode
    let items: [Item]
    let flags: [Flag]
    /// Present only under a schema with sections.
    let sections: [Section]?

    func draft(segments: [Segment]) -> NoteDraft {
      NoteDraft(
        title: title,
        oneLiner: oneLiner,
        mode: mode,
        items: items.map { item in
          DraftItem(
            kind: item.kind,
            text: item.text,
            wristText: item.wristText,
            owner: NoteSchema.owner(item.owner),
            due: NoteSchema.spokenDate(item.due),
            confidence: item.confidence,
            evidence: Evidence(
              segmentIDs: item.segmentIDs,
              timestampMilliseconds: NoteSchema.timestamp(
                of: item.quote,
                in: item.segmentIDs.first.flatMap { id in segments.first { $0.id == id } })
            ),
            quote: item.quote
          )
        },
        segments: segments,
        flags: flags.map { DraftFlag(markIndex: $0.mark, summary: $0.summary) },
        sections: (sections ?? []).map { NoteSection(heading: $0.heading, text: $0.text) }
      )
    }
  }

  static func owner(_ owner: Note.Owner) -> NoteKit.Owner {
    switch owner.kind {
    case "me": return .me
    case "others": return .others
    case "named":
      let name = owner.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return name.isEmpty ? .unknown : .named(name)
    default: return .unknown
    }
  }

  /// The due date as said. A kind missing the fields it needs is unclear.
  static func spokenDate(_ due: Note.Due) -> SpokenDate? {
    switch due.kind {
    case "none":
      return nil
    case "date":
      guard let month = due.month, let day = due.day else { return .ambiguous }
      return .date(year: due.year, month: month, day: day)
    case "daysAfterRecording":
      guard let days = due.days else { return .ambiguous }
      return .daysAfterRecording(days)
    case "weekday":
      guard let name = due.weekday, let index = weekdays.firstIndex(of: name.lowercased())
      else { return .ambiguous }
      return .weekday(index + 1, weeksAhead: due.weeksAhead ?? 0)
    default:
      return .ambiguous
    }
  }

  /// Where `quote` begins in `segment`, on the Engine's timeline. The
  /// transcript has no word timings, so the moment is placed in proportion to
  /// where the quote falls in the Segment's text. A quote that cannot be
  /// found points at the Segment's start.
  static func timestamp(of quote: String, in segment: Segment?) -> Int {
    guard let segment else { return 0 }
    let text = searchable(segment.text)
    let wanted = searchable(quote)
    guard !text.isEmpty, !wanted.isEmpty, let range = text.range(of: wanted) else {
      return segment.startMilliseconds
    }
    let offset = text.distance(from: text.startIndex, to: range.lowerBound)
    let fraction = Double(offset) / Double(text.count)
    return segment.startMilliseconds
      + Int((fraction * Double(segment.durationMilliseconds)).rounded())
  }

  /// Lowercased words separated by single spaces, without punctuation.
  private static func searchable(_ text: String) -> String {
    let lettersAndSpaces = String(
      text.lowercased().map { (character: Character) -> Character in
        character.isLetter || character.isNumber ? character : " "
      })
    return lettersAndSpaces.split(separator: " ").joined(separator: " ")
  }
}

extension NoteLanguage {
  /// The name the extraction prompt reads; nil when the speech decides.
  fileprivate var promptName: String? {
    switch self {
    case .automatic: nil
    case .english: "English"
    case .vietnamese: "Vietnamese"
    }
  }
}
