/// Maximum-weight one-to-one assignment (the Hungarian method): each row and
/// each column is used at most once, and the pairs chosen have the greatest
/// total weight. A `nil` cell can never be chosen.
public enum Assignment {
  public struct Pair: Hashable, Sendable {
    public let row: Int
    public let column: Int
  }

  public static func maximumWeight(_ weights: [[Double?]]) -> [Pair] {
    let rows = weights.count
    let columns = weights.map(\.count).max() ?? 0
    guard rows > 0, columns > 0 else { return [] }
    let size = max(rows, columns)
    let largest = weights.flatMap { $0.compactMap { $0 } }.max() ?? 0
    // Minimising cost = largest - weight; a forbidden or padded cell costs
    // more than any real one, and is dropped afterwards.
    let blocked = largest + 1
    var cost = Array(repeating: Array(repeating: blocked, count: size), count: size)
    for row in 0..<rows {
      for column in 0..<weights[row].count {
        if let weight = weights[row][column] { cost[row][column] = largest - weight }
      }
    }
    let assigned = minimumCost(cost)
    return (0..<rows).compactMap { row in
      let column = assigned[row]
      guard column < weights[row].count, weights[row][column] != nil else { return nil }
      return Pair(row: row, column: column)
    }
  }

  /// The column assigned to each row of a square cost matrix (Kuhn-Munkres
  /// with potentials, O(n³)).
  private static func minimumCost(_ cost: [[Double]]) -> [Int] {
    let size = cost.count
    var rowPotential = Array(repeating: 0.0, count: size + 1)
    var columnPotential = Array(repeating: 0.0, count: size + 1)
    // columnOwner[column] is the row (1-based) assigned to it; 0 is none.
    var columnOwner = Array(repeating: 0, count: size + 1)
    var way = Array(repeating: 0, count: size + 1)
    for row in 1...size {
      columnOwner[0] = row
      var column = 0
      var slack = Array(repeating: Double.infinity, count: size + 1)
      var used = Array(repeating: false, count: size + 1)
      repeat {
        used[column] = true
        let owner = columnOwner[column]
        var delta = Double.infinity
        var next = 0
        for candidate in 1...size where !used[candidate] {
          let reduced =
            cost[owner - 1][candidate - 1] - rowPotential[owner] - columnPotential[candidate]
          if reduced < slack[candidate] {
            slack[candidate] = reduced
            way[candidate] = column
          }
          if slack[candidate] < delta {
            delta = slack[candidate]
            next = candidate
          }
        }
        for candidate in 0...size {
          if used[candidate] {
            rowPotential[columnOwner[candidate]] += delta
            columnPotential[candidate] -= delta
          } else {
            slack[candidate] -= delta
          }
        }
        column = next
      } while columnOwner[column] != 0
      repeat {
        let previous = way[column]
        columnOwner[column] = columnOwner[previous]
        column = previous
      } while column != 0
    }
    var assigned = Array(repeating: 0, count: size)
    for column in 1...size where columnOwner[column] != 0 {
      assigned[columnOwner[column] - 1] = column - 1
    }
    return assigned
  }
}
