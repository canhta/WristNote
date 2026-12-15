import EngineKit
import Foundation
import NoteKit

extension ItemEquivalence {
  /// The judge's equivalence. The judge sees only the pairs worth judging
  /// (`worthJudging`): pairs that share no content word are not the same
  /// Item, which keeps a run to a few dozen calls. A pair the keyword rule
  /// accepts still goes to the judge, which catches the near-misses keywords
  /// let through (a changed owner, date, negation or object). A forbidden
  /// Item with a kind matches only a prediction of that kind.
  public static func judged(
    gold: GoldNote, predicted: [DraftItem], judge: any Judge
  ) async throws -> ItemEquivalence {
    let pairs = judgedPairs(gold: gold, predicted: predicted)
    let verdicts = try await Judging.each(pairs) { pair in
      try await judge.sameItem(gold: pair.gold, predicted: pair.predicted).pass
    }
    return filled(gold: gold, predicted: predicted, pairs: pairs, verdicts: verdicts)
  }

  /// The judge's equivalence as recorded in `book`, for a replay: the same
  /// pairs as `judged`, each verdict read instead of asked. Throws when the
  /// book lacks one, because the cassette no longer fits the scorer.
  public static func recorded(
    gold: GoldNote, predicted: [DraftItem], book: VerdictBook
  ) throws -> ItemEquivalence {
    let pairs = judgedPairs(gold: gold, predicted: predicted)
    let verdicts = try pairs.map { pair in
      guard let verdict = book.sameItem(gold: pair.gold, predicted: pair.predicted) else {
        throw VerdictBook.Unrecorded(question: "\(pair.gold) | \(pair.predicted)")
      }
      return verdict
    }
    return filled(gold: gold, predicted: predicted, pairs: pairs, verdicts: verdicts)
  }

  /// Every pair worth the judge's time: gold and forbidden Items against
  /// the predictions.
  static func judgedPairs(gold: GoldNote, predicted: [DraftItem]) -> [JudgedPair] {
    let topic = topicWords(gold)
    var pairs: [JudgedPair] = []
    for (row, goldItem) in gold.items.enumerated() {
      for (column, prediction) in predicted.enumerated()
      where worthJudging(
        goldItem.text, prediction.text, mustMention: goldItem.mustMention, topic: topic)
      {
        pairs.append(
          JudgedPair(
            table: .items, row: row, column: column, gold: goldItem.text,
            predicted: prediction.text))
      }
    }
    for (row, item) in gold.forbidden.enumerated() {
      for (column, prediction) in predicted.enumerated()
      where (item.kind == nil || item.kind == prediction.kind)
        && worthJudging(item.text, prediction.text, mustMention: item.mustMention, topic: topic)
      {
        pairs.append(
          JudgedPair(
            table: .forbidden, row: row, column: column, gold: item.text,
            predicted: prediction.text))
      }
    }
    return pairs
  }

  private static func filled(
    gold: GoldNote, predicted: [DraftItem], pairs: [JudgedPair], verdicts: [Bool]
  ) -> ItemEquivalence {
    let row = Array(repeating: false, count: predicted.count)
    var equivalence = ItemEquivalence(
      items: Array(repeating: row, count: gold.items.count),
      forbidden: Array(repeating: row, count: gold.forbidden.count))
    for (pair, same) in zip(pairs, verdicts) where same {
      switch pair.table {
      case .items: equivalence.items[pair.row][pair.column] = true
      case .forbidden: equivalence.forbidden[pair.row][pair.column] = true
      }
    }
    return equivalence
  }

  /// Whether a gold and a predicted Item could be the same Item: the keyword
  /// rule accepts them, or they share a content word that is not one of the
  /// Note's `topic` words.
  static func worthJudging(
    _ gold: String, _ predicted: String, mustMention: [String], topic: Set<String> = []
  ) -> Bool {
    let keywordsAccept = !mustMention.isEmpty && GoldItem.mentionsAll(mustMention, in: predicted)
    let shared = contentWords(gold).intersection(contentWords(predicted))
    return keywordsAccept || !shared.subtracting(topic).isEmpty
  }

  /// The words a Recording is about rather than the words that tell its
  /// Items apart: content words in at least three of the gold Items and in
  /// at least a quarter of them ("photosynthesis" in a lecture on it).
  /// Sharing one says nothing about whether two Items are the same (#67).
  static func topicWords(_ gold: GoldNote) -> Set<String> {
    let texts = gold.items.map(\.text)
    var counts: [String: Int] = [:]
    for text in texts {
      for word in contentWords(text) { counts[word, default: 0] += 1 }
    }
    let least = max(3, Int((Double(texts.count) / 4).rounded(.up)))
    return Set(counts.filter { $0.value >= least }.keys)
  }

  /// The folded words of `text` that carry meaning: three letters or more and
  /// not a function word.
  static func contentWords(_ text: String) -> Set<String> {
    Set(
      TranscriptTokens.tokens(text, folded: true).filter {
        $0.count >= 3 && !functionWords.contains($0)
      })
  }

  private static let functionWords: Set<String> = [
    "the", "and", "for", "with", "will", "about", "from", "this", "that", "you", "your", "our",
    "they", "them", "their", "has", "have", "had", "are", "was", "were", "been", "his", "her",
    "she", "him", "its", "into", "onto", "then", "than", "can", "did", "does", "not", "all",
    "any", "who", "what", "when", "need", "needs", "should", "would", "could", "i'll", "i'd",
    "cho", "cua", "voi", "minh", "anh", "chi", "nay", "nhe", "roi", "khong", "duoc", "nhung",
    "cac", "mot", "nhieu",
  ]
}

struct JudgedPair: Sendable {
  enum Table: Sendable { case items, forbidden }
  let table: Table
  let row: Int
  let column: Int
  let gold: String
  let predicted: String
}

/// How many gold questions a Note answers, checked by the judge: the QAG
/// summary-faithfulness check (ADR-0009).
public struct FaithfulnessCounts: Codable, Hashable, Sendable {
  public var questions: Int
  public var answered: Int

  public init(questions: Int, answered: Int) {
    self.questions = questions
    self.answered = answered
  }

  public static let zero = FaithfulnessCounts(questions: 0, answered: 0)

  /// The share of questions answered, or `nil` with none.
  public var rate: Double? { questions == 0 ? nil : Double(answered) / Double(questions) }

  public static func + (lhs: Self, rhs: Self) -> Self {
    FaithfulnessCounts(
      questions: lhs.questions + rhs.questions, answered: lhs.answered + rhs.answered)
  }

  /// Asks the judge whether `draft` gives each of `gold`'s reference answers.
  public static func judged(
    draft: NoteDraft, gold: GoldNote, judge: any Judge
  ) async throws -> FaithfulnessCounts {
    let note = noteText(draft)
    let verdicts = try await Judging.each(gold.questions) { question in
      try await judge.answers(question, in: note).pass
    }
    return FaithfulnessCounts(
      questions: verdicts.count, answered: verdicts.filter { $0 }.count)
  }

  /// The judge's checks as recorded in `book`. Throws when it lacks one.
  public static func recorded(
    draft: NoteDraft, gold: GoldNote, book: VerdictBook
  ) throws -> FaithfulnessCounts {
    let note = noteText(draft)
    let verdicts = try gold.questions.map { question in
      guard let verdict = book.answers(question, in: note) else {
        throw VerdictBook.Unrecorded(question: question.question)
      }
      return verdict
    }
    return FaithfulnessCounts(
      questions: verdicts.count, answered: verdicts.filter { $0 }.count)
  }

  /// The Note as the Wearer reads it: title, one-liner, the Template's
  /// sections and every Item.
  static func noteText(_ draft: NoteDraft) -> String {
    ([draft.title, draft.oneLiner] + draft.sections.map { "\($0.heading)\n\($0.text)" }
      + draft.items.map { "- \($0.text)" })
      .filter { !$0.isEmpty }.joined(separator: "\n")
  }
}

/// Runs judge calls a few at a time, keeping their order.
enum Judging {
  static let concurrentCalls = 8

  static func each<Input: Sendable, Output: Sendable>(
    _ inputs: [Input], _ call: @escaping @Sendable (Input) async throws -> Output
  ) async throws -> [Output] {
    try await withThrowingTaskGroup(of: (Int, Output).self) { group in
      var outputs: [Output?] = Array(repeating: nil, count: inputs.count)
      var next = 0
      func start() {
        let index = next
        let input = inputs[index]
        group.addTask { (index, try await call(input)) }
        next += 1
      }
      while next < min(concurrentCalls, inputs.count) { start() }
      while let (index, output) = try await group.next() {
        outputs[index] = output
        if next < inputs.count { start() }
      }
      return outputs.compactMap { $0 }
    }
  }
}
