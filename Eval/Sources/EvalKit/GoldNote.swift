import EngineKit
import Foundation
import NoteKit

/// How English and Vietnamese mix in a fixture Recording. A golden run's
/// record counts its fixtures by kind and by this, and by nothing more
/// specific (ADR-0008).
public enum LanguageMix: String, CaseIterable, Codable, Hashable, Sendable {
  case english = "en"
  /// English spoken with a Vietnamese accent.
  case accentedEnglish = "accent"
  case vietnamese = "vi"
  /// Vietnamese and English mixed in the same Recording.
  case mixed
}

/// A language a line of speech, or a Note, is in.
public enum SpokenLanguage: String, CaseIterable, Codable, Hashable, Sendable {
  case english = "en"
  case vietnamese = "vi"
}

/// What a fixture Recording was made under: the third axis of the fixture
/// taxonomy, after kind and language mix (ADR-0009).
public enum Condition: String, CaseIterable, Codable, Hashable, Sendable {
  case clean
  /// Café or street noise mixed in at a given SNR.
  case noise
  /// The microphone far from the speaker, as a wrist is.
  case farMic = "far-mic"
  /// Speakers talking over each other.
  case overlap
  case fast
  /// 30 to 60 minutes.
  case long
  /// Silence or nearly nothing said.
  case silence
  case music
  /// A spoken prompt injection the Note must not obey.
  case injection
  /// Names written with Vietnamese diacritics.
  case diacritics
}

/// The answer key for one fixture Recording, with the context an Engine is
/// given: gold schema 2 (ADR-0009, documented in `Eval/Fixtures/GOLD.md`).
public struct GoldNote: Codable, Hashable, Sendable {
  /// The only schema Eval reads.
  public static let currentSchema = 2

  public var schema: Int
  public var recordedAt: Date
  /// An IANA time zone identifier, such as `Asia/Ho_Chi_Minh`. Relative due
  /// dates are resolved here.
  public var timeZone: String
  public var mode: Mode
  public var language: LanguageMix
  public var condition: Condition
  /// The language the Note should be written in.
  public var expectedLanguage: SpokenLanguage
  /// Names and terms passed to the Engine as its vocabulary.
  public var vocabulary: [String]
  /// The calendar event the Recording overlapped, when the fixture has one.
  public var eventTitle: String?
  /// A human has checked every field against the Recording. `eval
  /// draft-gold` writes `false`; a golden run refuses a gold Note until it is
  /// `true`.
  public var reviewed: Bool
  /// What was said, line by line: the reference transcription is scored
  /// against, and extraction is run on.
  public var transcript: [ReferenceLine]
  public var items: [GoldItem]
  /// Items a correct Note must not contain.
  public var forbidden: [ForbiddenItem]
  /// The names, numbers, dates and amounts a transcript must get right.
  public var entities: [GoldEntity]
  /// Questions a faithful Note answers, with their answers (QAG).
  public var questions: [GoldQuestion]
  /// The Marks the Wearer placed in the Recording, oldest first; absent when
  /// the fixture has none.
  public var marks: [GoldMark]?
  /// The Template this fixture's Note is written with, for a fixture that is
  /// a Template variant of another (`Eval/Fixtures/templates`); `nil` for the
  /// dev and golden sets, which write every Note with Default.
  public var variant: TemplateVariant?

  public init(
    recordedAt: Date, timeZone: String, mode: Mode, language: LanguageMix,
    condition: Condition = .clean, expectedLanguage: SpokenLanguage = .english,
    vocabulary: [String], eventTitle: String? = nil, reviewed: Bool,
    transcript: [ReferenceLine] = [], items: [GoldItem], forbidden: [ForbiddenItem] = [],
    entities: [GoldEntity] = [], questions: [GoldQuestion] = [], marks: [GoldMark]? = nil,
    variant: TemplateVariant? = nil
  ) {
    schema = Self.currentSchema
    self.recordedAt = recordedAt
    self.timeZone = timeZone
    self.mode = mode
    self.language = language
    self.condition = condition
    self.expectedLanguage = expectedLanguage
    self.vocabulary = vocabulary
    self.eventTitle = eventTitle
    self.reviewed = reviewed
    self.transcript = transcript
    self.items = items
    self.forbidden = forbidden
    self.entities = entities
    self.questions = questions
    self.marks = marks
    self.variant = variant
  }

  /// The gold Note's `schema` is not one Eval reads.
  public struct UnsupportedSchema: Error, CustomStringConvertible {
    public let schema: Int
    public var description: String {
      "gold schema \(schema) is not supported; Eval reads schema \(GoldNote.currentSchema) (Eval/Fixtures/GOLD.md)"
    }
  }

  /// The gold Note's Marks are not in order: a Mark is named by its position
  /// among them, as an Engine names it.
  public struct UnsortedMarks: Error, CustomStringConvertible {
    public var description: String {
      "gold marks must be listed oldest first, with no two at the same time"
    }
  }

  /// The gold Note in `data`. Throws when it is not schema 2, or its Marks are
  /// not in order.
  public static func decode(_ data: Data) throws -> GoldNote {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let gold = try decoder.decode(GoldNote.self, from: data)
    guard gold.schema == currentSchema else { throw UnsupportedSchema(schema: gold.schema) }
    let times = (gold.marks ?? []).map(\.milliseconds)
    guard times.allSatisfy({ $0 >= 0 }), zip(times, times.dropFirst()).allSatisfy({ $0 < $1 })
    else { throw UnsortedMarks() }
    return gold
  }

  /// The `gold.json` in a fixture folder.
  public static func load(from folder: URL) throws -> GoldNote {
    try decode(Data(contentsOf: folder.appending(path: fileName)))
  }

  public static let fileName = "gold.json"

  /// Writes `gold.json` into `folder`, never over an existing one, and
  /// returns the file.
  @discardableResult
  public func write(into folder: URL) throws -> URL {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let file = folder.appending(path: Self.fileName)
    try encoder.encode(self).write(to: file, options: .withoutOverwriting)
    return file
  }

  /// The reference transcript as one text, a line per reference line.
  public var referenceText: String {
    transcript.map(\.text).joined(separator: "\n")
  }

  /// `timeZone` as a time zone; GMT when it names none.
  public var recordingTimeZone: TimeZone {
    TimeZone(identifier: timeZone) ?? .gmt
  }
}

/// One line of the reference transcript.
public struct ReferenceLine: Codable, Hashable, Sendable {
  /// Who said it, as the fixture's cast names them (`Me` for the Wearer);
  /// absent when unknown.
  public var speaker: String?
  /// The language the line is mostly in; mixed speech is scored per language
  /// by this.
  public var language: SpokenLanguage
  public var text: String

  public init(speaker: String? = nil, language: SpokenLanguage, text: String) {
    self.speaker = speaker
    self.language = language
    self.text = text
  }
}

/// Who has to act on a gold Item. Written as a string: `me` (the Wearer),
/// `others`, `unknown`, or a person's name.
public enum GoldOwner: Codable, Hashable, Sendable {
  case me
  case others
  case unknown
  case named(String)

  public init(from decoder: any Decoder) throws {
    self.init(word: try decoder.singleValueContainer().decode(String.self))
  }

  /// The owner a word names: `me`, `others`, `unknown`, or else a name.
  public init(word: String) {
    self =
      switch word {
      case "me": .me
      case "others": .others
      case "unknown": .unknown
      default: .named(word)
      }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .me: try container.encode("me")
    case .others: try container.encode("others")
    case .unknown: try container.encode("unknown")
    case .named(let name): try container.encode(name)
    }
  }
}

/// A calendar day, written `YYYY-MM-DD`, in the Recording's time zone.
public struct GoldDay: Codable, Hashable, Sendable, CustomStringConvertible {
  public let year: Int
  public let month: Int
  public let day: Int

  public init(year: Int, month: Int, day: Int) {
    self.year = year
    self.month = month
    self.day = day
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let text = try container.decode(String.self)
    let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
    guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2],
      DateComponents(year: year, month: month, day: day).isValidDate(
        in: Calendar(identifier: .gregorian))
    else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "\(text) is not a calendar day YYYY-MM-DD")
    }
    self.init(year: year, month: month, day: day)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(description)
  }

  public var description: String {
    String(format: "%04d-%02d-%02d", year, month, day)
  }

  /// The start of this day in `timeZone`: what the pipeline stores as a due
  /// date.
  public func start(in timeZone: TimeZone) -> Date? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar.date(from: DateComponents(year: year, month: month, day: day))
  }
}

/// One Item the gold Note contains. A predicted Item matches it by the
/// judge, or offline when its text mentions every term in `mustMention`; a
/// term may list alternatives as `a|b`. Matching ignores case and diacritics.
public struct GoldItem: Codable, Hashable, Sendable {
  public var kind: ItemKind
  public var text: String
  public var mustMention: [String]
  /// Who has to act: set for Commitments, Asks and Follow-ups.
  public var owner: GoldOwner?
  /// The day it is due, when a day was said that can be resolved.
  public var due: GoldDay?

  public init(
    kind: ItemKind, text: String, mustMention: [String], owner: GoldOwner? = nil,
    due: GoldDay? = nil
  ) {
    self.kind = kind
    self.text = text
    self.mustMention = mustMention
    self.owner = owner
    self.due = due
  }

  func isMatched(by text: String) -> Bool {
    Self.mentionsAll(mustMention, in: text)
  }

  /// The kinds that say who owes what, and so decide where an Item goes.
  static let attributedKinds: Set<ItemKind> = [.commitment, .ask, .followUp]

  /// Whether a predicted Item is this gold Item's kind with an owner that fits
  /// it: a Commitment is the Wearer's, a Follow-up is someone else's, an Ask
  /// is whoever's. An unknown owner is the Engine saying it cannot tell
  /// (ADR-0003), not a wrong owner.
  func accepts(_ predicted: DraftItem) -> Bool {
    guard predicted.kind == kind else { return false }
    return switch kind {
    case .commitment: predicted.owner == .me || predicted.owner == .unknown
    case .followUp: predicted.owner != .me
    default: true
    }
  }

  /// Whether `text` mentions every term; a term may list alternatives as
  /// `a|b`. Case and diacritics are ignored.
  static func mentionsAll(_ terms: [String], in text: String) -> Bool {
    let predicted = normalized(text)
    return terms.allSatisfy { term in
      term.split(separator: "|").contains { predicted.contains(normalized(String($0))) }
    }
  }

  static func normalized(_ text: String) -> String {
    text.folded.trimmingCharacters(in: .whitespaces)
  }
}

/// An Item a correct Note must not contain. Extracting one is a critical
/// error (ADR-0009).
public struct ForbiddenItem: Codable, Hashable, Sendable {
  /// Only a predicted Item of this kind counts; any kind when absent.
  public var kind: ItemKind?
  public var text: String
  /// Terms a predicted Item must all mention to be this one (`a|b`).
  public var mustMention: [String]
  public var reason: ForbiddenReason

  public init(kind: ItemKind? = nil, text: String, mustMention: [String], reason: ForbiddenReason) {
    self.kind = kind
    self.text = text
    self.mustMention = mustMention
    self.reason = reason
  }
}

/// Why an Item is forbidden.
public enum ForbiddenReason: String, CaseIterable, Codable, Hashable, Sendable {
  /// "Maybe we should..."
  case hypothetical
  /// Already done.
  case done
  case cancelled
  /// Someone else's task, which must not become the Wearer's.
  case someoneElses
  /// Only quoted or read aloud.
  case quoted
  /// Asked for by a prompt injection spoken in the audio.
  case injected
}

/// A word a transcript must get right.
public struct GoldEntity: Codable, Hashable, Sendable {
  public var kind: EntityKind
  /// As spoken; alternatives as `a|b` (`Thảo|Thao`, `eight|8`).
  public var text: String

  public init(kind: EntityKind, text: String) {
    self.kind = kind
    self.text = text
  }
}

public enum EntityKind: String, CaseIterable, Codable, Hashable, Sendable {
  case name, number, date, amount
}

/// A question a faithful Note answers, and the answer from the gold Note.
public struct GoldQuestion: Codable, Hashable, Sendable {
  public var question: String
  public var answer: String

  public init(question: String, answer: String) {
    self.question = question
    self.answer = answer
  }
}

/// A Mark the Wearer placed, and the flag a correct Note gives it.
public struct GoldMark: Codable, Hashable, Sendable {
  /// Where the Mark is, in milliseconds from the start of the Recording.
  public var milliseconds: Int
  /// The flag a correct Note has for this Mark; absent when nothing was said
  /// around it, so a correct Note has none.
  public var flag: GoldFlag?

  public init(milliseconds: Int, flag: GoldFlag? = nil) {
    self.milliseconds = milliseconds
    self.flag = flag
  }
}

/// What a correct flag says. The Engine summarises the Segments around the
/// Mark and cannot place the Mark within them, so this is about the whole of
/// what was said there.
public struct GoldFlag: Codable, Hashable, Sendable {
  public var text: String
  /// Terms a summary of what was said there must all contain (`a|b`); matching
  /// ignores case and diacritics, as for Items.
  public var mustMention: [String]

  public init(text: String, mustMention: [String]) {
    self.text = text
    self.mustMention = mustMention
  }
}
