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
    let transcript = transcript(segments, turns: input.segments)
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
      \(marksSection(input.marks.compactMap { $0.speaking(in: segments) }, in: segments))
      Transcript Segments:
      \(transcript)
      """
  }

  /// The Segments, one to a line; in one where several people speak, a new
  /// line starts with each: "Speaker A: ", in the order they are first heard.
  private static func transcript(_ segments: [Segment], turns audio: [SegmentAudio]) -> String {
    var voices: [Int] = []
    for turn in audio.flatMap(\.turns) where !voices.contains(turn.speaker) {
      voices.append(turn.speaker)
    }
    return segments.map { segment in
      let turns = audio.first { $0.id == segment.id }?.turns ?? []
      let parts = SpokenParts.parts(of: segment.text, turns: turns)
      guard !parts.isEmpty else { return "[\(segment.id)] \(segment.text)" }
      let lines = parts.map { "\(label(voices.firstIndex(of: $0.speaker) ?? 0)): \($0.text)" }
      return "[\(segment.id)] " + lines.joined(separator: "\n")
    }.joined(separator: "\n")
  }

  private static func label(_ voice: Int) -> String {
    let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    return SpeakerLabels.word + " "
      + (letters.indices.contains(voice) ? String(letters[voice]) : "\(voice + 1)")
  }

  /// The Marks the Wearer placed, each with the Segments said around it and
  /// the words being said then: a Segment holds up to a minute of speech, and
  /// the model sees no times to find the moment by (#82). Empty when there
  /// are none.
  private static func marksSection(_ marks: [MarkContext], in segments: [Segment]) -> String {
    guard !marks.isEmpty else { return "" }
    let lines = marks.map { mark in
      let seconds = mark.milliseconds / 1000
      let time = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
      let ids = mark.segmentIDs.map(String.init).joined(separator: ", ")
      let words = mark.words(in: segments)
      return "Mark \(mark.index) at \(time): Segments \(ids)"
        + (words.isEmpty ? "" : ", at the words \"\(words)\"")
    }
    return
      "\nMarks the Wearer placed. A flag says only what the words at its Mark say, not the rest of the Segment:\n"
      + lines.joined(separator: "\n") + "\n"
  }

  /// Weekday names as the schema spells them, Sunday first, so a name's
  /// index plus one is its `Calendar` weekday number.
  static let weekdays = [
    "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
  ]

  /// A commitment is what the Wearer agreed to do themselves (GLOSSARY): one
  /// the model says a named person or others owe is that person's, so it is
  /// what the Wearer waits on from them, a follow-up. An unknown owner stays a
  /// commitment, the hedge the prompt asks for when a promise is unclear.
  static func kind(_ kind: ItemKind, ownedBy owner: Owner) -> ItemKind {
    switch (kind, owner) {
    case (.commitment, .named), (.commitment, .others): .followUp
    default: kind
    }
  }

  /// At most `ItemContent.wristTextWordLimit` words, one space apart: the
  /// strict schema holds the model to the limit as it writes (Structured
  /// Outputs support `pattern` on strings).
  static let wristTextPattern = "^\\S+( \\S+){0,\(ItemContent.wristTextWordLimit - 1)}$"

  static var jsonSchema: [String: Any] {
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
        "hour": nullableInteger,
        "minute": nullableInteger,
      ],
      "required": [
        "kind", "year", "month", "day", "days", "weekday", "weeksAhead", "hour", "minute",
      ],
      "additionalProperties": false,
    ]
    let item: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": ItemKind.allCases.map(\.rawValue)],
        "text": ["type": "string"],
        "toDoTitle": ["type": "string"],
        "toDoDetails": ["type": "string"],
        "urgent": ["type": "boolean"],
        "wristText": ["type": "string", "pattern": wristTextPattern],
        "owner": owner,
        "due": due,
        "confidence": ["type": "number"],
        "segmentIDs": ["type": "array", "items": ["type": "integer"]],
        "quote": ["type": "string"],
      ],
      "required": [
        "kind", "text", "toDoTitle", "toDoDetails", "urgent", "wristText", "owner", "due",
        "confidence", "segmentIDs", "quote",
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
    // The language the Note is written in, English or Vietnamese (ADR-0010).
    // It sorts first in the body, so the model settles it before it writes
    // anything else. The draft does
    // not keep it: the text itself is the Note's language.
    let properties: [String: Any] = [
      "chosenLanguage": ["type": "string", "enum": ["en", "vi"]],
      "title": ["type": "string"],
      "oneLiner": ["type": "string"],
      "mode": ["type": "string", "enum": ["memo", "meeting", "lecture"]],
      "items": ["type": "array", "items": item],
      "flags": ["type": "array", "items": flag],
    ]
    let required = ["chosenLanguage", "title", "oneLiner", "mode", "items", "flags"]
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
      let hour: Int?
      let minute: Int?
    }
    struct Item: Decodable {
      let kind: ItemKind
      let text: String
      let toDoTitle: String
      let toDoDetails: String
      let urgent: Bool
      let wristText: String
      let owner: Owner
      /// Absent from what the Apple Engine asks for, which reads it itself.
      let due: Due?
      let confidence: Double
      let segmentIDs: [Int]
      let quote: String
    }
    struct Flag: Decodable {
      let mark: Int
      let summary: String
    }
    let chosenLanguage: String?
    let title: String
    let oneLiner: String
    let mode: Mode
    let items: [Item]
    let flags: [Flag]

    func draft(segments: [Segment]) -> NoteDraft {
      let labels = SpeakerLabels(segments: segments, vietnamese: chosenLanguage == "vi")
      return NoteDraft(
        title: labels.removed(from: title),
        oneLiner: labels.removed(from: oneLiner),
        mode: mode,
        items: items.map { item in
          let owner = labels.removed(from: NoteSchema.owner(item.owner))
          return DraftItem(
            kind: NoteSchema.kind(item.kind, ownedBy: owner),
            text: labels.removed(from: item.text),
            title: labels.removed(from: item.toDoTitle),
            details: labels.removed(from: item.toDoDetails),
            wristText: labels.removed(from: item.wristText),
            owner: owner,
            due: item.due.flatMap(NoteSchema.spokenDate),
            dueTime: item.due.flatMap(NoteSchema.spokenTime),
            priority: item.urgent ? .high : nil,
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
        flags: flags.map {
          DraftFlag(markIndex: $0.mark, summary: labels.removed(from: $0.summary))
        }
      )
    }
  }

  static func owner(_ owner: Note.Owner) -> NoteKit.Owner {
    switch owner.kind {
    case "me": return .me
    case "others": return .others
    case "named":
      let name = owner.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return namedOwner(name)
    default: return .unknown
    }
  }

  /// Who a "named" owner is. The on-device model puts the schema's own words in
  /// the name: a person called "me" is the Wearer, whose promise would else
  /// become someone else's (#92).
  private static func namedOwner(_ name: String) -> NoteKit.Owner {
    switch name.lowercased() {
    case "me", "i", "wearer", "the wearer": .me
    case "others", "someone", "một người": .others
    case "", "named", "unknown": .unknown
    default: .named(name)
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

  /// The time of day said with the due date; nil without a day or an hour,
  /// or for a time no clock has.
  static func spokenTime(_ due: Note.Due) -> SpokenTime? {
    guard due.kind != "none", let hour = due.hour, (0...23).contains(hour) else { return nil }
    let minute = due.minute ?? 0
    guard (0...59).contains(minute) else { return nil }
    return SpokenTime(hour: hour, minute: minute)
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

  /// The sentence of `segments` that holds `quote`; nil when none holds it
  /// whole.
  static func sentence(saying quote: String, in segments: [Segment]) -> String? {
    segments.lazy.flatMap { $0.text.split { ".?!\n".contains($0) } }.map(String.init)
      .first { wasSaid(quote, in: $0) }
  }

  /// Whether `quote` was said in `text`: its words, in order, whatever their
  /// case and punctuation.
  static func wasSaid(_ quote: String, in text: String) -> Bool {
    let wanted = searchable(quote)
    return !wanted.isEmpty && " \(searchable(text)) ".contains(" \(wanted) ")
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
  /// The language the Wearer chose; nil when the speech decides.
  var chosen: SpokenLanguage? {
    switch self {
    case .automatic: nil
    case .english: .english
    case .vietnamese: .vietnamese
    }
  }

  /// The name the extraction prompt reads; nil when the speech decides.
  var promptName: String? { chosen?.promptName }
}
