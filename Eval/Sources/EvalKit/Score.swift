import EngineKit
import NoteKit

/// How one Engine draft compares with its gold Note.
public struct Score: Hashable, Sendable {
  public var goldCommitments: Int
  /// Gold Commitments matched by a predicted Commitment.
  public var recalledCommitments: Int
  public var predictedItems: Int
  /// Predicted Items, of any kind, that match no gold Item.
  public var hallucinatedItems: Int

  public init(
    goldCommitments: Int, recalledCommitments: Int, predictedItems: Int, hallucinatedItems: Int
  ) {
    self.goldCommitments = goldCommitments
    self.recalledCommitments = recalledCommitments
    self.predictedItems = predictedItems
    self.hallucinatedItems = hallucinatedItems
  }

  public init(draft: NoteDraft, gold: GoldNote) {
    let goldCommitments = gold.items.filter { $0.kind == .commitment }
    let predictedCommitments = draft.items.filter { $0.kind == .commitment }
    self.init(
      goldCommitments: goldCommitments.count,
      recalledCommitments: goldCommitments.filter { goldItem in
        predictedCommitments.contains { goldItem.isMatched(by: $0.text) }
      }.count,
      predictedItems: draft.items.count,
      hallucinatedItems: draft.items.filter { predicted in
        !gold.items.contains { $0.isMatched(by: predicted.text) }
      }.count
    )
  }

  /// Every fixture's counts pooled.
  public static func total(_ scores: [Score]) -> Score {
    Score(
      goldCommitments: scores.map(\.goldCommitments).reduce(0, +),
      recalledCommitments: scores.map(\.recalledCommitments).reduce(0, +),
      predictedItems: scores.map(\.predictedItems).reduce(0, +),
      hallucinatedItems: scores.map(\.hallucinatedItems).reduce(0, +)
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
}
