import Foundation
import NoteKit

/// The Note shape an extraction model must return, as a strict JSON schema
/// for structured output, and its decoding into a `NoteDraft`.
enum NoteSchema {
  static let instructions = """
    You turn the transcript of one Recording into a Note for the Wearer: the one person \
    who recorded it on their watch and owns the Note. Write every Item from the Wearer's \
    point of view, in the language of the transcript.

    Item kinds:
    - commitment: something the Wearer agreed or decided to do themselves.
    - ask: something another person requested of the Wearer.
    - followUp: something the Wearer is waiting on from someone else.
    - decision: something that was decided.
    - keyPoint: an important fact or idea worth remembering.
    - task: a to-do that is neither the Wearer's stated commitment nor an ask.
    - openQuestion: a question left unanswered.

    Rules:
    - Use only what the transcript says. Never invent names, dates, numbers or Items.
    - A person's name appears only if it was spoken; keep proper nouns as spoken.
    - owner: "me" for the Wearer, "others" for someone unnamed, "named" with the name \
    when a spoken name owns it, "unknown" when ownership is unclear. When ownership is \
    unclear, use "unknown" and a confidence of at most 0.5.
    - confidence: 0 to 1, how sure you are the Item is right.
    - due: a calendar date (yyyy-MM-dd) only when a date or a relative day was said; \
    resolve relative days ("Friday", "tomorrow") against the recording date. Otherwise \
    null. If the date is ambiguous, null.
    - text: one full sentence. wristText: the same Item in at most 8 words.
    - segmentIDs: the IDs of the Segments the Item is drawn from; at least one.
    - title: at most 60 characters. oneLiner: one sentence, at most 140 characters.
    - mode: memo for a short personal note, meeting for a conversation between people, \
    lecture for one dominant speaker teaching.
    - Do not repeat the same Item under two kinds. Fewer, correct Items beat many.
    """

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
    return """
      Recording date: \(day) (time zone \(input.timeZone.identifier))
      Mode chosen by the Wearer: \(input.mode.rawValue)

      Transcript Segments:
      \(transcript)
      """
  }

  static var jsonSchema: [String: Any] {
    let nullableString: [String: Any] = ["type": ["string", "null"]]
    let owner: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": ["me", "others", "named", "unknown"]],
        "name": nullableString,
      ],
      "required": ["kind", "name"],
      "additionalProperties": false,
    ]
    let item: [String: Any] = [
      "type": "object",
      "properties": [
        "kind": ["type": "string", "enum": ItemKind.allCases.map(\.rawValue)],
        "text": ["type": "string"],
        "wristText": ["type": "string"],
        "owner": owner,
        "due": nullableString,
        "confidence": ["type": "number"],
        "segmentIDs": ["type": "array", "items": ["type": "integer"]],
      ],
      "required": ["kind", "text", "wristText", "owner", "due", "confidence", "segmentIDs"],
      "additionalProperties": false,
    ]
    return [
      "type": "object",
      "properties": [
        "title": ["type": "string"],
        "oneLiner": ["type": "string"],
        "mode": ["type": "string", "enum": ["memo", "meeting", "lecture"]],
        "items": ["type": "array", "items": item],
      ],
      "required": ["title", "oneLiner", "mode", "items"],
      "additionalProperties": false,
    ]
  }

  /// The model's reply under `jsonSchema`.
  struct Note: Decodable {
    struct Owner: Decodable {
      let kind: String
      let name: String?
    }
    struct Item: Decodable {
      let kind: ItemKind
      let text: String
      let wristText: String
      let owner: Owner
      let due: String?
      let confidence: Double
      let segmentIDs: [Int]
    }
    let title: String
    let oneLiner: String
    let mode: Mode
    let items: [Item]

    func draft(segments: [Segment], timeZone: TimeZone) -> NoteDraft {
      NoteDraft(
        title: title,
        oneLiner: oneLiner,
        mode: mode,
        items: items.map { item in
          let owner = NoteSchema.owner(item.owner)
          let confidence = min(max(item.confidence, 0), 1)
          return ItemContent(
            kind: item.kind,
            text: item.text,
            wristText: item.wristText,
            owner: owner,
            due: item.due.flatMap { NoteSchema.date($0, in: timeZone) },
            confidence: owner == .unknown ? min(confidence, 0.5) : confidence,
            evidence: Evidence(
              segmentIDs: item.segmentIDs,
              timestampMilliseconds: segments.first { item.segmentIDs.contains($0.id) }?
                .startMilliseconds ?? 0
            )
          )
        },
        segments: segments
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

  /// The start of a `yyyy-MM-dd` day in `timeZone`, or `nil` if it is not one.
  static func date(_ text: String, in timeZone: TimeZone) -> Date? {
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
    guard components.isValidDate(in: calendar) else { return nil }
    return calendar.date(from: components)
  }
}
