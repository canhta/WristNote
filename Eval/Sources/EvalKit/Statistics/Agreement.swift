import Foundation

/// How far two raters agree on the same items: accuracy against a reference
/// and Cohen's kappa, which corrects agreement for chance (κ = (p_o − p_e) /
/// (1 − p_e)). Plain accuracy on skewed labels flatters; kappa does not.
public struct Agreement: Codable, Hashable, Sendable {
  public let items: Int
  public let agreed: Int
  /// The agreement expected from the raters' label frequencies alone.
  public let expected: Double

  /// Agreement between `reference` and `rated`, label by label; `nil` when
  /// they do not label the same number of items.
  public init?<Label: Hashable>(reference: [Label], rated: [Label]) {
    guard reference.count == rated.count else { return nil }
    self.init(pairs: zip(reference, rated).map { (reference: $0, rated: $1) })
  }

  /// Agreement over items each labelled by both raters.
  public init<Label: Hashable>(pairs: [(reference: Label, rated: Label)]) {
    items = pairs.count
    agreed = pairs.filter { $0.reference == $0.rated }.count
    var counts: [Label: (reference: Int, rated: Int)] = [:]
    for pair in pairs {
      counts[pair.reference, default: (0, 0)].reference += 1
      counts[pair.rated, default: (0, 0)].rated += 1
    }
    let total = Double(items)
    expected =
      items == 0
      ? 0
      : counts.values.map { Double($0.reference) * Double($0.rated) }.reduce(0, +) / (total * total)
  }

  /// Share of items labelled alike; 1 for no items.
  public var accuracy: Double { items == 0 ? 1 : Double(agreed) / Double(items) }

  /// 1 when the raters agree on everything, 0 when they agree no more than
  /// chance, negative when they agree less. 1 when chance already predicts
  /// perfect agreement and they agree.
  public var kappa: Double {
    guard expected < 1 else { return accuracy == 1 ? 1 : 0 }
    return (accuracy - expected) / (1 - expected)
  }
}
