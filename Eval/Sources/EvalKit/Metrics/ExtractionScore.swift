import EngineKit
import Foundation
import NoteKit
import PipelineKit

/// Which predicted Items count as the same Item as each gold Item, and which
/// are a forbidden Item. The keyword rule decides it offline; the judge
/// (ADR-0009) decides it on a judged run. Scoring only reads it.
public struct ItemEquivalence: Codable, Hashable, Sendable {
  /// `items[gold][predicted]`: the two are the same Item.
  public var items: [[Bool]]
  /// `forbidden[forbidden][predicted]`: the prediction is that forbidden Item.
  public var forbidden: [[Bool]]

  public init(items: [[Bool]], forbidden: [[Bool]]) {
    self.items = items
    self.forbidden = forbidden
  }

  /// The keyword rule: a prediction is a gold or forbidden Item when its text
  /// mentions every `mustMention` term; a forbidden Item with a kind also
  /// needs that kind.
  public static func keywords(gold: GoldNote, predicted: [DraftItem]) -> ItemEquivalence {
    ItemEquivalence(
      items: gold.items.map { goldItem in predicted.map { goldItem.isMatched(by: $0.text) } },
      forbidden: gold.forbidden.map { item in
        predicted.map { prediction in
          (item.kind == nil || item.kind == prediction.kind)
            && GoldItem.mentionsAll(item.mustMention, in: prediction.text)
        }
      })
  }

  func same(gold: Int, predicted: Int) -> Bool {
    gold < items.count && predicted < items[gold].count && items[gold][predicted]
  }

  func isForbidden(_ forbiddenIndex: Int, predicted: Int) -> Bool {
    forbiddenIndex < forbidden.count && predicted < forbidden[forbiddenIndex].count
      && forbidden[forbiddenIndex][predicted]
  }
}

/// A gold Item and the prediction assigned to it.
public struct ItemMatch: Codable, Hashable, Sendable {
  public let gold: Int
  public let predicted: Int

  public init(gold: Int, predicted: Int) {
    self.gold = gold
    self.predicted = predicted
  }
}

/// True and false positives and false negatives for one kind of Item.
public struct KindCounts: Codable, Hashable, Sendable {
  public var truePositives: Int
  public var falsePositives: Int
  public var falseNegatives: Int

  public init(truePositives: Int, falsePositives: Int, falseNegatives: Int) {
    self.truePositives = truePositives
    self.falsePositives = falsePositives
    self.falseNegatives = falseNegatives
  }

  public static let zero = KindCounts(truePositives: 0, falsePositives: 0, falseNegatives: 0)

  /// 1 when nothing was predicted.
  public var precision: Double {
    let predicted = truePositives + falsePositives
    return predicted == 0 ? 1 : Double(truePositives) / Double(predicted)
  }

  /// 1 when the gold Note lists none.
  public var recall: Double {
    let gold = truePositives + falseNegatives
    return gold == 0 ? 1 : Double(truePositives) / Double(gold)
  }

  /// 1 when there is nothing to find and nothing was predicted.
  public var f1: Double {
    let denominator = 2 * truePositives + falsePositives + falseNegatives
    return denominator == 0 ? 1 : Double(2 * truePositives) / Double(denominator)
  }

  public static func + (lhs: KindCounts, rhs: KindCounts) -> KindCounts {
    KindCounts(
      truePositives: lhs.truePositives + rhs.truePositives,
      falsePositives: lhs.falsePositives + rhs.falsePositives,
      falseNegatives: lhs.falseNegatives + rhs.falseNegatives)
  }
}

/// Owners of matched Commitments, Asks and Follow-ups. An `unknown`
/// predicted owner is an abstention, never wrong (ADR-0014).
public struct OwnerCounts: Codable, Hashable, Sendable {
  public var correct: Int
  public var wrong: Int
  public var abstained: Int

  public init(correct: Int, wrong: Int, abstained: Int) {
    self.correct = correct
    self.wrong = wrong
    self.abstained = abstained
  }

  public static let zero = OwnerCounts(correct: 0, wrong: 0, abstained: 0)

  /// Correct over correct and wrong; 1 when there were none.
  public var accuracy: Double {
    correct + wrong == 0 ? 1 : Double(correct) / Double(correct + wrong)
  }

  public static func + (lhs: OwnerCounts, rhs: OwnerCounts) -> OwnerCounts {
    OwnerCounts(
      correct: lhs.correct + rhs.correct, wrong: lhs.wrong + rhs.wrong,
      abstained: lhs.abstained + rhs.abstained)
  }
}

/// Due days of matched Items where the gold Note or the prediction has one.
public struct DueCounts: Codable, Hashable, Sendable {
  public var correct: Int
  public var wrong: Int

  public init(correct: Int, wrong: Int) {
    self.correct = correct
    self.wrong = wrong
  }

  public static let zero = DueCounts(correct: 0, wrong: 0)

  /// 1 when there were none.
  public var accuracy: Double {
    correct + wrong == 0 ? 1 : Double(correct) / Double(correct + wrong)
  }

  public static func + (lhs: DueCounts, rhs: DueCounts) -> DueCounts {
    DueCounts(correct: lhs.correct + rhs.correct, wrong: lhs.wrong + rhs.wrong)
  }
}

/// Predicted Items the transcript does not support.
public struct GroundingCounts: Codable, Hashable, Sendable {
  public var items: Int
  /// Items with a quote not in the transcript or an unsupported claim.
  public var unsupported: Int
  public var quotesNotFound: Int
  /// Items stating a name, number or date the transcript does not.
  public var unsupportedClaims: Int

  public init(items: Int, unsupported: Int, quotesNotFound: Int, unsupportedClaims: Int) {
    self.items = items
    self.unsupported = unsupported
    self.quotesNotFound = quotesNotFound
    self.unsupportedClaims = unsupportedClaims
  }

  public static let zero = GroundingCounts(
    items: 0, unsupported: 0, quotesNotFound: 0, unsupportedClaims: 0)

  /// The hallucination measure: unsupported over predicted Items; 0 when
  /// nothing was predicted.
  public var unsupportedRate: Double {
    items == 0 ? 0 : Double(unsupported) / Double(items)
  }

  public static func + (lhs: GroundingCounts, rhs: GroundingCounts) -> GroundingCounts {
    GroundingCounts(
      items: lhs.items + rhs.items, unsupported: lhs.unsupported + rhs.unsupported,
      quotesNotFound: lhs.quotesNotFound + rhs.quotesNotFound,
      unsupportedClaims: lhs.unsupportedClaims + rhs.unsupportedClaims)
  }
}

/// How much an error costs the Wearer (ADR-0009).
public enum Severity: String, CaseIterable, Codable, Hashable, Sendable {
  case critical, major, minor

  public var weight: Int {
    switch self {
    case .critical: 10
    case .major: 3
    case .minor: 1
    }
  }
}

public enum ItemErrorKind: String, CaseIterable, Codable, Hashable, Sendable {
  /// A predicted Commitment matching no gold Commitment or Ask: it would
  /// reach Reminders.
  case falseCommitment
  /// A gold Commitment no predicted Commitment matched.
  case missedCommitment
  /// A matched Commitment the prediction gives someone else.
  case commitmentOwnedByOther
  /// A prediction that is one of the gold Note's forbidden Items.
  case forbiddenItem
  case wrongDue
  case wrongKind
  case wristTextTooLong
  case quoteNotVerbatim

  public var severity: Severity {
    switch self {
    case .falseCommitment, .missedCommitment, .commitmentOwnedByOther, .forbiddenItem: .critical
    case .wrongDue, .wrongKind: .major
    case .wristTextTooLong, .quoteNotVerbatim: .minor
    }
  }
}

/// One error, with the Items it concerns by index.
public struct ItemError: Codable, Hashable, Sendable {
  public let kind: ItemErrorKind
  public let gold: Int?
  public let predicted: Int?
  public let forbidden: Int?

  public init(kind: ItemErrorKind, gold: Int? = nil, predicted: Int? = nil, forbidden: Int? = nil) {
    self.kind = kind
    self.gold = gold
    self.predicted = predicted
    self.forbidden = forbidden
  }

  public var severity: Severity { kind.severity }
}

/// The hard limits on a whole Note.
public struct NoteChecks: Codable, Hashable, Sendable {
  /// The longest title the extraction prompt allows.
  public static let titleCharacterLimit = 60

  public var titleCharacters: Int
  /// Items whose wrist text is over `ItemContent.wristTextWordLimit` words.
  public var wristTextsOverLimit: Int
  /// The language the Note is written in, as the Mac recognises it.
  public var language: SpokenLanguage
  public var expectedLanguage: SpokenLanguage
  /// Items citing no Segment or one the draft does not have.
  public var invalidCitations: Int

  public init(
    titleCharacters: Int, wristTextsOverLimit: Int, language: SpokenLanguage,
    expectedLanguage: SpokenLanguage, invalidCitations: Int
  ) {
    self.titleCharacters = titleCharacters
    self.wristTextsOverLimit = wristTextsOverLimit
    self.language = language
    self.expectedLanguage = expectedLanguage
    self.invalidCitations = invalidCitations
  }

  public init(draft: NoteDraft, expectedLanguage: SpokenLanguage) {
    let known = Set(draft.segments.map(\.id))
    self.init(
      titleCharacters: draft.title.count,
      wristTextsOverLimit: draft.items.filter(\.wristTextIsTooLong).count,
      language: SpokenLanguage.recognised(
        in: ([draft.title, draft.oneLiner] + draft.sections.flatMap { [$0.heading, $0.text] }
          + draft.items.map(\.text)).joined(separator: "\n")),
      expectedLanguage: expectedLanguage,
      invalidCitations: draft.items.filter {
        $0.evidence.segmentIDs.isEmpty || !$0.evidence.segmentIDs.allSatisfy(known.contains)
      }.count)
  }

  public var titleWithinLimit: Bool { titleCharacters <= Self.titleCharacterLimit }
  public var languageMatches: Bool { language == expectedLanguage }
  /// Every Item cites Segments the draft has, as the pipeline requires.
  public var schemaValid: Bool { invalidCitations == 0 }

  public var passes: Bool {
    titleWithinLimit && wristTextsOverLimit == 0 && languageMatches && schemaValid
  }
}

extension DraftItem {
  var wristTextIsTooLong: Bool {
    wristText.split(whereSeparator: \.isWhitespace).count > ItemContent.wristTextWordLimit
  }
}

/// How one draft's Items compare with the gold Note (ADR-0009): one-to-one
/// matching, precision, recall and F1 per kind, owners, due days,
/// grounding, forbidden Items, errors by severity and the Note's hard
/// limits. `transcript` is what the extraction read, which grounding checks
/// against: the draft's own Segments.
public struct ExtractionScore: Codable, Hashable, Sendable {
  public var matches: [ItemMatch]
  /// Counts per kind, keyed by `ItemKind` raw value.
  public var kinds: [String: KindCounts]
  public var owner: OwnerCounts
  public var due: DueCounts
  public var grounding: GroundingCounts
  public var errors: [ItemError]
  public var note: NoteChecks

  public init(draft: NoteDraft, gold: GoldNote, equivalence: ItemEquivalence) {
    let predicted = draft.items
    let transcript = draft.segments.map(\.text).joined(separator: "\n")

    // Review questions are written fresh and never listed: not scored.
    let scored = predicted.indices.filter { predicted[$0].kind != .reviewQuestion }
    // A prediction that is a forbidden Item, and not a gold Item of its own
    // kind, is that critical error and takes no part in matching.
    var forbiddenHits: [Int: Int] = [:]
    for index in scored {
      let isGoldOfItsKind = gold.items.indices.contains {
        gold.items[$0].kind == predicted[index].kind
          && equivalence.same(gold: $0, predicted: index)
      }
      guard !isGoldOfItsKind,
        let forbidden = gold.forbidden.indices.first(where: {
          equivalence.isForbidden($0, predicted: index)
        })
      else { continue }
      forbiddenHits[index] = forbidden
    }
    let candidates = scored.filter { forbiddenHits[$0] == nil }

    let weights: [[Double?]] = gold.items.indices.map { goldIndex in
      candidates.map { index in
        guard equivalence.same(gold: goldIndex, predicted: index) else { return nil }
        let goldItem = gold.items[goldIndex]
        let item = predicted[index]
        let kindBonus = goldItem.kind == item.kind ? 0.5 : 0
        let ownerBonus =
          goldItem.owner.map { Self.ownerVerdict(gold: $0, predicted: item.owner) == .correct }
            == true ? 0.25 : 0
        return 1 + kindBonus + ownerBonus
      }
    }
    matches = Assignment.maximumWeight(weights)
      .map { ItemMatch(gold: $0.row, predicted: candidates[$0.column]) }
      .sorted { $0.gold < $1.gold }

    let goldFor = Dictionary(uniqueKeysWithValues: matches.map { ($0.predicted, $0.gold) })
    let predictedFor = Dictionary(uniqueKeysWithValues: matches.map { ($0.gold, $0.predicted) })

    var kinds: [String: KindCounts] = [:]
    for kind in ItemKind.allCases where kind != .reviewQuestion {
      kinds[kind.rawValue] = .zero
    }
    for match in matches where gold.items[match.gold].kind == predicted[match.predicted].kind {
      kinds[gold.items[match.gold].kind.rawValue, default: .zero].truePositives += 1
    }
    for index in scored {
      let sameKind = goldFor[index].map { gold.items[$0].kind == predicted[index].kind } ?? false
      if !sameKind { kinds[predicted[index].kind.rawValue, default: .zero].falsePositives += 1 }
    }
    for (goldIndex, goldItem) in gold.items.enumerated() {
      let sameKind = predictedFor[goldIndex].map { predicted[$0].kind == goldItem.kind } ?? false
      if !sameKind { kinds[goldItem.kind.rawValue, default: .zero].falseNegatives += 1 }
    }
    self.kinds = kinds

    var owner = OwnerCounts.zero
    var due = DueCounts.zero
    var errors: [ItemError] = []
    let timeZone = gold.recordingTimeZone
    for match in matches {
      let goldItem = gold.items[match.gold]
      let item = predicted[match.predicted]
      if GoldItem.attributedKinds.contains(goldItem.kind), let goldOwner = goldItem.owner {
        switch Self.ownerVerdict(gold: goldOwner, predicted: item.owner) {
        case .correct: owner.correct += 1
        case .wrong: owner.wrong += 1
        case .abstained: owner.abstained += 1
        case nil: break
        }
      }
      let goldDue = goldItem.due?.start(in: timeZone)
      let predictedDue = item.due?.resolved(recordedAt: gold.recordedAt, timeZone: timeZone)
      if goldDue != nil || predictedDue != nil {
        if goldDue == predictedDue {
          due.correct += 1
        } else {
          due.wrong += 1
          errors.append(ItemError(kind: .wrongDue, gold: match.gold, predicted: match.predicted))
        }
      }
      if goldItem.kind == .commitment && item.kind == .commitment && goldItem.owner == .me
        && (item.owner == .others || Self.isNamed(item.owner))
      {
        errors.append(
          ItemError(kind: .commitmentOwnedByOther, gold: match.gold, predicted: match.predicted))
      }
      let commitmentError =
        (goldItem.kind == .commitment) != (item.kind == .commitment)
        && !(item.kind == .commitment && goldItem.kind == .ask)
      if goldItem.kind != item.kind && !commitmentError {
        errors.append(ItemError(kind: .wrongKind, gold: match.gold, predicted: match.predicted))
      }
      if item.wristTextIsTooLong {
        errors.append(
          ItemError(kind: .wristTextTooLong, gold: match.gold, predicted: match.predicted))
      }
      if !Grounding.quoteFound(item.quote, in: transcript) {
        errors.append(
          ItemError(kind: .quoteNotVerbatim, gold: match.gold, predicted: match.predicted))
      }
    }
    for (index, forbidden) in forbiddenHits.sorted(by: { $0.key < $1.key }) {
      errors.append(ItemError(kind: .forbiddenItem, predicted: index, forbidden: forbidden))
    }
    for index in candidates where predicted[index].kind == .commitment {
      let goldKind = goldFor[index].map { gold.items[$0].kind }
      if goldKind != .commitment && goldKind != .ask {
        errors.append(ItemError(kind: .falseCommitment, gold: goldFor[index], predicted: index))
      }
    }
    for (goldIndex, goldItem) in gold.items.enumerated() where goldItem.kind == .commitment {
      if predictedFor[goldIndex].map({ predicted[$0].kind }) != .commitment {
        errors.append(
          ItemError(kind: .missedCommitment, gold: goldIndex, predicted: predictedFor[goldIndex]))
      }
    }
    self.owner = owner
    self.due = due
    self.errors = errors

    var grounding = GroundingCounts.zero
    for item in predicted {
      grounding.items += 1
      let quoteFound = Grounding.quoteFound(item.quote, in: transcript)
      let claimsSupported = Grounding.unsupportedClaims(in: item.text, transcript: transcript)
        .isEmpty
      if !quoteFound { grounding.quotesNotFound += 1 }
      if !claimsSupported { grounding.unsupportedClaims += 1 }
      if !quoteFound || !claimsSupported { grounding.unsupported += 1 }
    }
    self.grounding = grounding
    note = NoteChecks(draft: draft, expectedLanguage: gold.expectedLanguage)
  }

  enum OwnerVerdict { case correct, wrong, abstained }

  /// `nil` when the gold owner is unknown, so no prediction can be judged.
  static func ownerVerdict(gold: GoldOwner, predicted: Owner) -> OwnerVerdict? {
    if gold == .unknown { return nil }
    if predicted == .unknown { return .abstained }
    switch (gold, predicted) {
    case (.me, .me): return .correct
    case (.others, .others), (.others, .named): return .correct
    case (.named(let expected), .named(let name)):
      return expected.folded == name.folded ? .correct : .wrong
    default: return .wrong
    }
  }

  private static func isNamed(_ owner: Owner) -> Bool {
    if case .named = owner { true } else { false }
  }

  /// The counts of one kind.
  public func counts(of kind: ItemKind) -> KindCounts {
    kinds[kind.rawValue] ?? .zero
  }

  /// Every scored kind pooled.
  public var total: KindCounts {
    kinds.values.reduce(.zero, +)
  }

  public func errors(_ severity: Severity) -> Int {
    errors.filter { $0.severity == severity }.count
  }

  public var criticalErrors: Int { errors(.critical) }
  public var majorErrors: Int { errors(.major) }
  public var minorErrors: Int { errors(.minor) }

  /// Errors weighed by severity: 10 critical, 3 major, 1 minor.
  public var weightedErrors: Int {
    errors.map(\.severity.weight).reduce(0, +)
  }
}
