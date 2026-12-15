import EngineKit
import Foundation
import NoteKit

/// How one fixture's Items match and whether its Note answers the gold
/// questions: by the judge, by verdicts recorded from it, or by the keyword
/// rule with no question check.
public struct Judgement: Hashable, Sendable {
  public let endToEnd: ItemEquivalence
  public let onReference: ItemEquivalence
  /// `nil` when no judge checked the questions.
  public let faithfulness: FaithfulnessCounts?
  /// How many of the Template's requested sections the Note made from the
  /// audio has and follows; `nil` when the fixture has no Template variant or
  /// no judge checked it.
  public let adherence: AdherenceCounts?

  /// The keyword rule on both Notes.
  public static func keywords(gold: GoldNote, made: NoteDraft, reference: NoteDraft) -> Judgement {
    Judgement(
      endToEnd: .keywords(gold: gold, predicted: made.items),
      onReference: .keywords(gold: gold, predicted: reference.items),
      faithfulness: nil, adherence: nil)
  }

  /// The judge on both Notes and the questions, or the keyword rule without
  /// one.
  public static func live(
    gold: GoldNote, made: NoteDraft, reference: NoteDraft, judge: (any Judge)?
  ) async throws -> Judgement {
    guard let judge else { return .keywords(gold: gold, made: made, reference: reference) }
    return Judgement(
      endToEnd: try await .judged(gold: gold, predicted: made.items, judge: judge),
      onReference: try await .judged(gold: gold, predicted: reference.items, judge: judge),
      faithfulness: try await .judged(draft: made, gold: gold, judge: judge),
      adherence: try await .judged(draft: made, gold: gold, judge: judge))
  }

  /// The verdicts in `book`, or the keyword rule when the cassette was
  /// recorded without the judge.
  public static func recorded(
    gold: GoldNote, made: NoteDraft, reference: NoteDraft, book: VerdictBook?
  ) throws -> Judgement {
    guard let book else { return .keywords(gold: gold, made: made, reference: reference) }
    return Judgement(
      endToEnd: try .recorded(gold: gold, predicted: made.items, book: book),
      onReference: try .recorded(gold: gold, predicted: reference.items, book: book),
      faithfulness: try .recorded(draft: made, gold: gold, book: book),
      adherence: try .recorded(draft: made, gold: gold, book: book))
  }
}

/// Judge verdicts kept in a cassette, so a replay scores judged matching
/// offline exactly as the live run did. Only pass or fail is kept: a replay
/// needs no reason, and a cassette stays small.
public struct VerdictBook: Codable, Hashable, Sendable {
  public struct ItemVerdict: Codable, Hashable, Sendable {
    public let gold: String
    public let predicted: String
    public let pass: Bool
  }

  public struct AnswerVerdict: Codable, Hashable, Sendable {
    public let question: String
    public let answer: String
    public let note: String
    public let pass: Bool
  }

  /// A requested section's verdict. The Template and transcript are the
  /// fixture's own, so the key is the section and the Note's sections.
  public struct AdherenceEntry: Codable, Hashable, Sendable {
    public let heading: String
    public let focus: String
    public let note: String
    public let present: Bool
    public let pass: Bool
  }

  /// The judge model that gave them.
  public let model: String
  public private(set) var items: [ItemVerdict]
  public private(set) var answers: [AnswerVerdict]
  public private(set) var adherence: [AdherenceEntry]

  public init(
    model: String, items: [ItemVerdict] = [], answers: [AnswerVerdict] = [],
    adherence: [AdherenceEntry] = []
  ) {
    self.model = model
    self.items = items
    self.answers = answers
    self.adherence = adherence
  }

  private enum CodingKeys: String, CodingKey { case model, items, answers, adherence }

  /// A book without adherence verdicts is stored without the key, as every
  /// book of a fixture with no Template variant is.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      model: try container.decode(String.self, forKey: .model),
      items: try container.decode([ItemVerdict].self, forKey: .items),
      answers: try container.decode([AnswerVerdict].self, forKey: .answers),
      adherence: try container.decodeIfPresent([AdherenceEntry].self, forKey: .adherence) ?? [])
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(model, forKey: .model)
    try container.encode(items, forKey: .items)
    try container.encode(answers, forKey: .answers)
    if !adherence.isEmpty { try container.encode(adherence, forKey: .adherence) }
  }

  public func adheres(_ check: AdherenceCheck) -> AdherenceVerdict? {
    adherence.first {
      $0.heading == check.section.heading && $0.focus == check.section.focus
        && $0.note == check.noteText
    }.map { AdherenceVerdict(reason: "recorded", present: $0.present, pass: $0.pass) }
  }

  mutating func add(_ check: AdherenceCheck, _ verdict: AdherenceVerdict) {
    guard adheres(check) == nil else { return }
    adherence.append(
      AdherenceEntry(
        heading: check.section.heading, focus: check.section.focus, note: check.noteText,
        present: verdict.present, pass: verdict.pass))
  }

  public func sameItem(gold: String, predicted: String) -> Bool? {
    items.first { $0.gold == gold && $0.predicted == predicted }?.pass
  }

  public func answers(_ question: GoldQuestion, in note: String) -> Bool? {
    answers.first {
      $0.question == question.question && $0.answer == question.answer && $0.note == note
    }?.pass
  }

  mutating func add(_ verdict: ItemVerdict) {
    if sameItem(gold: verdict.gold, predicted: verdict.predicted) == nil { items.append(verdict) }
  }

  mutating func add(_ verdict: AnswerVerdict) {
    let question = GoldQuestion(question: verdict.question, answer: verdict.answer)
    if answers(question, in: verdict.note) == nil { answers.append(verdict) }
  }

  /// The verdicts one fixture's scoring needs: its gold and forbidden Items
  /// against the Items of `drafts`, and its questions against the end-to-end
  /// Notes in `made`.
  public func verdicts(for gold: GoldNote, drafts: [NoteDraft], made: [NoteDraft]) -> VerdictBook {
    let goldTexts = Set(gold.items.map(\.text) + gold.forbidden.map(\.text))
    let predicted = Set(drafts.flatMap(\.items).map(\.text))
    let notes = Set(made.map(FaithfulnessCounts.noteText))
    let questions = Set(gold.questions.map { $0.question + "\u{1F}" + $0.answer })
    let sections = Set(
      (gold.variant?.template.sections ?? []).map { $0.heading + "\u{1F}" + $0.focus })
    let sectionNotes = Set(made.map { AdherenceCheck.noteText($0.sections) })
    return VerdictBook(
      model: model,
      items: items.filter { goldTexts.contains($0.gold) && predicted.contains($0.predicted) },
      answers: answers.filter {
        questions.contains($0.question + "\u{1F}" + $0.answer) && notes.contains($0.note)
      },
      adherence: adherence.filter {
        sections.contains($0.heading + "\u{1F}" + $0.focus) && sectionNotes.contains($0.note)
      })
  }

  /// A cassette lacks a verdict its scoring needs: record it again.
  public struct Unrecorded: Error, CustomStringConvertible {
    public let question: String
    public var description: String {
      "a cassette has no judge verdict for \"\(question)\"; record it again with `eval record`"
    }
  }
}

/// A judge that keeps every verdict it passes on, for `eval record`.
public actor RecordingJudge: Judge {
  public nonisolated let model: String
  private let judge: any Judge
  public private(set) var book: VerdictBook

  public init(_ judge: any Judge) {
    self.judge = judge
    model = judge.model
    book = VerdictBook(model: judge.model)
  }

  public func sameItem(gold: String, predicted: String) async throws -> JudgeVerdict {
    let verdict = try await judge.sameItem(gold: gold, predicted: predicted)
    book.add(VerdictBook.ItemVerdict(gold: gold, predicted: predicted, pass: verdict.pass))
    return verdict
  }

  public func answers(_ question: GoldQuestion, in note: String) async throws -> JudgeVerdict {
    let verdict = try await judge.answers(question, in: note)
    book.add(
      VerdictBook.AnswerVerdict(
        question: question.question, answer: question.answer, note: note, pass: verdict.pass))
    return verdict
  }

  public func adheres(_ check: AdherenceCheck) async throws -> AdherenceVerdict {
    let verdict = try await judge.adheres(check)
    book.add(check, verdict)
    return verdict
  }

  public func tokens() async -> TokenUsage { await judge.tokens() }
}
