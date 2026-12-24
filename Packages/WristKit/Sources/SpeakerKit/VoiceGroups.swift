/// One turn with the voice print of its audio alone.
struct VoicedTurn: Hashable {
  let startMilliseconds: Int
  let endMilliseconds: Int
  /// The voice the diarizer gave it.
  let voice: Int
  let print: [Float]

  var milliseconds: Int { endMilliseconds - startMilliseconds }
}

/// Corrects the diarizer's voices with a voice print per turn. In a short
/// conversation the diarizer joins two people of one sex into one voice, or
/// splits one person in two, though the prints of their turns are far apart or
/// alike: on AMI and the dev fixtures (#92), one person's turns are about 0.6 to
/// 0.9 alike and two people's under 0.35.
enum VoiceGroups {
  /// Turns less alike than this, on average, are two people.
  static let apart: Float = 0.3
  /// Voices more alike than this are one person.
  static let alike: Float = 0.65
  /// Shorter turns have too little voice to found a group on; they join one.
  static let shortestFoundingTurn = 2_000
  /// A group that speaks less than this in all is a poor print, not a person.
  static let shortestGroup = 3_000

  /// The voice of each of `turns`, in their order.
  static func voices(of turns: [VoicedTurn]) -> [Int] {
    var groups: [[Int]] = []
    for voice in Set(turns.map(\.voice)).sorted() {
      groups += split(turns.indices.filter { turns[$0].voice == voice }, of: turns)
    }
    while let pair = closest(groups.map { center(of: $0, in: turns) }), pair.likeness >= alike {
      groups[pair.first] += groups[pair.second]
      groups.remove(at: pair.second)
    }
    var voices = Array(repeating: 0, count: turns.count)
    for (voice, group) in groups.enumerated() {
      for turn in group { voices[turn] = voice }
    }
    return voices
  }

  /// One diarizer voice's turns as the people heard in them.
  private static func split(_ members: [Int], of turns: [VoicedTurn]) -> [[Int]] {
    let founding = members.filter { turns[$0].milliseconds >= shortestFoundingTurn }
    var groups = joined(founding, of: turns).filter { group in
      group.map { turns[$0].milliseconds }.reduce(0, +) >= shortestGroup
    }
    guard groups.count > 1 else { return [members] }
    let centers = groups.map { center(of: $0, in: turns) }
    let placed = Set(groups.joined())
    for turn in members where !placed.contains(turn) {
      let print = unit(turns[turn].print)
      let nearest = centers.indices.max {
        likeness(print, centers[$0]) < likeness(print, centers[$1])
      }
      if let nearest { groups[nearest].append(turn) }
    }
    return groups
  }

  /// `members` joined two groups at a time, the most alike first, until every
  /// two groups are `apart` (average linkage).
  private static func joined(_ members: [Int], of turns: [VoicedTurn]) -> [[Int]] {
    var groups = members.map { [$0] }
    let prints = members.map { unit(turns[$0].print) }
    var alikeness = prints.map { print in prints.map { likeness(print, $0) } }
    while groups.count > 1 {
      var best = (first: 0, second: 1)
      for first in groups.indices {
        for second in groups.indices where second > first {
          if alikeness[first][second] > alikeness[best.first][best.second] {
            best = (first, second)
          }
        }
      }
      guard alikeness[best.first][best.second] >= apart else { break }
      let sizes = (Float(groups[best.first].count), Float(groups[best.second].count))
      for other in groups.indices {
        let average =
          (alikeness[best.first][other] * sizes.0 + alikeness[best.second][other] * sizes.1)
          / (sizes.0 + sizes.1)
        alikeness[best.first][other] = average
        alikeness[other][best.first] = average
      }
      groups[best.first] += groups[best.second]
      groups.remove(at: best.second)
      alikeness.remove(at: best.second)
      for row in alikeness.indices { alikeness[row].remove(at: best.second) }
    }
    return groups
  }

  private static func closest(
    _ centers: [[Float]]
  ) -> (first: Int, second: Int, likeness: Float)? {
    var best: (first: Int, second: Int, likeness: Float)?
    for first in centers.indices {
      for second in centers.indices where second > first {
        let likeness = likeness(centers[first], centers[second])
        if likeness > best?.likeness ?? -.infinity { best = (first, second, likeness) }
      }
    }
    return best
  }

  /// A group's print: its turns', the longer counting for more.
  private static func center(of group: [Int], in turns: [VoicedTurn]) -> [Float] {
    guard let first = group.first else { return [] }
    var sum = Array(repeating: Float(0), count: turns[first].print.count)
    for turn in group {
      let weight = Float(turns[turn].milliseconds)
      for (index, value) in unit(turns[turn].print).enumerated() { sum[index] += value * weight }
    }
    return unit(sum)
  }

  private static func unit(_ print: [Float]) -> [Float] {
    let length = likeness(print, print).squareRoot()
    return length > 0 ? print.map { $0 / length } : print
  }

  private static func likeness(_ one: [Float], _ other: [Float]) -> Float {
    zip(one, other).reduce(0) { $0 + $1.0 * $1.1 }
  }
}
