import Foundation
import FoundationModels
import NoteKit

/// The shapes the Apple Engine asks Foundation Models to generate, by guided
/// generation (developer.apple.com/documentation/foundationmodels/generable,
/// .../guide(description:_:)). Their properties have the names and values of
/// the OpenAI Engine's JSON schemas, so generated content decodes into the
/// same `NoteSchema.Note` and `AnswerSchema.Answer` and becomes a draft the
/// same way.
enum AppleSchema {
  /// The most a window's answer holds. Guided generation stops an array at its
  /// maximum, so a model that repeats an Item until the context is full ends
  /// instead; `AppleEngine.answerReserve` is the room these leave.
  static let maxItems = 10
  static let maxFlags = 6
  static let maxSegmentIDs = 4

  @Generable
  struct Note {
    @Guide(description: "The language the Note is written in.", .anyOf(["en", "vi"]))
    var chosenLanguage: String
    @Guide(description: "At most 60 characters.")
    var title: String
    @Guide(description: "One sentence, at most 140 characters.")
    var oneLiner: String
    @Guide(.anyOf(["memo", "meeting", "lecture"]))
    var mode: String
    @Guide(.maximumCount(AppleSchema.maxItems))
    var items: [Item]
    @Guide(.maximumCount(AppleSchema.maxFlags))
    var flags: [Flag]
  }

  /// An Item starts with the words it is drawn from: properties are generated
  /// in order, so what follows is written from speech already found (#123).
  @Generable
  struct Item {
    @Guide(description: "The first 3 to 8 words of where it was said, copied exactly.")
    var quote: String
    @Guide(.anyOf(ItemKind.allCases.map(\.rawValue)))
    var kind: String
    @Guide(description: "One full sentence.")
    var text: String
    @Guide(description: "For commitment, task and ask: a short imperative title. Else empty.")
    var toDoTitle: String
    @Guide(description: "For commitment, task and ask: what, for whom, why, as said. Else empty.")
    var toDoDetails: String
    @Guide(description: "True only when the speech says it is urgent.")
    var urgent: Bool
    @Guide(description: "The same Item in at most 8 words.")
    var wristText: String
    var owner: Owner
    var due: Due
    @Guide(.range(0...1))
    var confidence: Double
    @Guide(
      description: "The Segments the Item is drawn from, at least one.",
      .maximumCount(AppleSchema.maxSegmentIDs))
    var segmentIDs: [Int]
  }

  @Generable
  struct Owner {
    @Guide(.anyOf(["me", "others", "named", "unknown"]))
    var kind: String
    @Guide(description: "The spoken name, only when kind is named.")
    var name: String?
  }

  @Generable
  struct Due {
    @Guide(.anyOf(["none", "date", "daysAfterRecording", "weekday", "ambiguous"]))
    var kind: String
    var year: Int?
    var month: Int?
    var day: Int?
    var days: Int?
    @Guide(.anyOf(NoteSchema.weekdays))
    var weekday: String?
    var weeksAhead: Int?
    @Guide(description: "The hour, 0 to 23, only when a time of day was said.")
    var hour: Int?
    var minute: Int?
  }

  @Generable
  struct Flag {
    var mark: Int
    @Guide(description: "One sentence, at most 200 characters.")
    var summary: String
  }

  /// The parts of a Note that come from the whole Recording, written from
  /// the windows of a transcript too long for one request.
  @Generable
  struct Overview {
    @Guide(description: "The language the Note is written in.", .anyOf(["en", "vi"]))
    var chosenLanguage: String
    @Guide(description: "At most 60 characters.")
    var title: String
    @Guide(description: "One sentence, at most 140 characters.")
    var oneLiner: String
    @Guide(.anyOf(["memo", "meeting", "lecture"]))
    var mode: String
  }

  @Generable
  struct Answer {
    var inTranscript: Bool
    @Guide(description: "At most 60 words, in the language of the question.")
    var answer: String
    @Guide(.maximumCount(AppleSchema.maxSegmentIDs))
    var segmentIDs: [Int]
  }

  /// `content` decoded as `Value`, the shape the OpenAI Engine decodes.
  static func decode<Value: Decodable>(_ content: GeneratedContent, as: Value.Type) throws
    -> Value
  {
    guard let value = try? JSONDecoder().decode(Value.self, from: Data(content.jsonString.utf8))
    else { throw EngineError.malformedResponse }
    return value
  }

  /// The overview's fields, as decoded.
  struct DecodedOverview: Decodable {
    let title: String
    let oneLiner: String
    let mode: Mode
  }
}
