import EngineKit
import NoteKit

/// How one Engine draft compares with its gold Note.
public struct Score: Hashable, Sendable {
  public var goldCommitments: Int
  /// Gold Commitments matched by a predicted Commitment the Wearer owns.
  public var recalledCommitments: Int
  public var predictedItems: Int
  /// Predicted Items, of any kind, that match no gold Item.
  public var hallucinatedItems: Int
  /// Predicted Commitments, Asks and Follow-ups that match a gold Item by its
  /// words but not by kind or owner.
  public var misattributedItems: Int

  public init(
    goldCommitments: Int, recalledCommitments: Int, predictedItems: Int, hallucinatedItems: Int,
    misattributedItems: Int
  ) {
    self.goldCommitments = goldCommitments
    self.recalledCommitments = recalledCommitments
    self.predictedItems = predictedItems
    self.hallucinatedItems = hallucinatedItems
    self.misattributedItems = misattributedItems
  }

  public init(draft: NoteDraft, gold: GoldNote) {
    let goldCommitments = gold.items.filter { $0.kind == .commitment }
    let predictedCommitments = draft.items.filter { $0.kind == .commitment }
    let verdicts = draft.items.map { Self.verdict(of: $0, in: gold) }
    self.init(
      goldCommitments: goldCommitments.count,
      recalledCommitments: goldCommitments.filter { goldItem in
        predictedCommitments.contains { goldItem.isMatched(by: $0.text) && goldItem.accepts($0) }
      }.count,
      predictedItems: draft.items.count,
      hallucinatedItems: verdicts.filter { $0 == .hallucinated }.count,
      misattributedItems: verdicts.filter { $0 == .misattributed }.count
    )
  }

  /// What a predicted Item is, against the gold Note.
  public enum Verdict: Hashable, Sendable {
    case correct
    /// Matches a gold Item by its words, but is a Commitment, Ask or
    /// Follow-up of the wrong kind or owner, so it would go to the wrong place.
    case misattributed
    /// Matches no gold Item.
    case hallucinated
  }

  public static func verdict(of predicted: DraftItem, in gold: GoldNote) -> Verdict {
    let matches = gold.items.filter { $0.isMatched(by: predicted.text) }
    if matches.isEmpty { return .hallucinated }
    guard GoldItem.attributedKinds.contains(predicted.kind) else { return .correct }
    return matches.contains { $0.accepts(predicted) } ? .correct : .misattributed
  }

  /// Every fixture's counts pooled.
  public static func total(_ scores: [Score]) -> Score {
    Score(
      goldCommitments: scores.map(\.goldCommitments).reduce(0, +),
      recalledCommitments: scores.map(\.recalledCommitments).reduce(0, +),
      predictedItems: scores.map(\.predictedItems).reduce(0, +),
      hallucinatedItems: scores.map(\.hallucinatedItems).reduce(0, +),
      misattributedItems: scores.map(\.misattributedItems).reduce(0, +)
    )
  }

  /// Recalled over gold Commitments; 1 when the gold Note has none.
  public var commitmentRecall: Double {
    goldCommitments == 0 ? 1 : Double(recalledCommitments) / Double(goldCommitments)
  }

  /// Hallucinated over predicted Items; 0 when nothing was predicted.
  public var hallucinationRate: Double {
    predictedItems == 0 ? 0 : Double(hallucinatedItems) / Double(predictedItems)
  }

  /// Misattributed over predicted Items; 0 when nothing was predicted.
  public var misattributionRate: Double {
    predictedItems == 0 ? 0 : Double(misattributedItems) / Double(predictedItems)
  }
}
