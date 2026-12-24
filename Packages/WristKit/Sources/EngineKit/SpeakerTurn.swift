import Foundation
import NoteKit

/// A stretch one person speaks in, in milliseconds from the start of the
/// audio it was found in.
public struct SpeakerTurn: Hashable, Sendable {
  public let startMilliseconds: Int
  public let endMilliseconds: Int
  /// Which voice it is: the same number for the same voice in one Recording.
  public let speaker: Int

  public init(startMilliseconds: Int, endMilliseconds: Int, speaker: Int) {
    self.startMilliseconds = startMilliseconds
    self.endMilliseconds = endMilliseconds
    self.speaker = speaker
  }
}

/// A Segment's text divided among the people heard in it. A transcription has
/// no times, and cutting the audio at each change of voice costs words where
/// people talk over each other (#92), so the text is divided by how long each
/// turn lasts, preferring to change speaker where a sentence ends.
enum SpokenParts {
  struct Part: Hashable {
    let speaker: Int
    let text: String
  }

  /// What changing speaker costs after a comma and inside a clause, and what a
  /// turn with no words costs, next to a turn that is one tolerance too long.
  private static let commaCost = 2.0
  private static let wordCost = 6.0
  private static let emptyCost = 6.0
  /// How far a turn's text may stray from its length, since people speak faster and slower.
  private static let tolerance = 0.4
  private static let toleranceCharacters = 15.0

  static func parts(of text: String, turns: [SpeakerTurn]) -> [Part] {
    let turns = merged(turns)
    let words = text.split(whereSeparator: \.isWhitespace)
    let spoken = turns.reduce(0) { $0 + $1.milliseconds }
    guard let first = turns.first, !words.isEmpty, spoken > 0 else { return [] }
    guard turns.count > 1 else { return [Part(speaker: first.speaker, text: text)] }

    // `lengths[n]` is how many characters the first n words take.
    let lengths = words.reduce(into: [0.0]) { $0.append(($0.last ?? 0) + Double($1.count + 1)) }
    let rate = (lengths.last ?? 0) / Double(spoken)
    let changeCosts =
      words.indices.map { index in
        index == 0 ? 0 : changeCost(after: words[index - 1])
      } + [0]

    // The cheapest way to give the first n words to the turns so far, and
    // where the last of those turns starts.
    var costs = [0.0] + words.map { _ in Double.infinity }
    var starts: [[Int]] = []
    for turn in turns {
      let expected = Double(turn.milliseconds) * rate
      let spread = tolerance * expected
      let variance = spread * spread + toleranceCharacters * toleranceCharacters
      var next = costs.map { _ in Double.infinity }
      var start = costs.map { _ in 0 }
      for end in costs.indices {
        for from in 0...end where costs[from] < .infinity {
          let stray = lengths[end] - lengths[from] - expected
          let cost =
            costs[from] + stray * stray / variance + changeCosts[end]
            + (from == end ? emptyCost : 0)
          if cost < next[end] {
            next[end] = cost
            start[end] = from
          }
        }
      }
      costs = next
      starts.append(start)
    }

    var parts: [Part] = []
    var end = words.count
    for (turn, start) in zip(turns, starts).reversed() {
      if start[end] < end {
        parts.append(
          Part(speaker: turn.speaker, text: words[start[end]..<end].joined(separator: " ")))
      }
      end = start[end]
    }
    return parts.reversed()
  }

  private static func changeCost(after word: Substring) -> Double {
    guard let last = word.last(where: { !"\"'”’)»".contains($0) }) else { return wordCost }
    if ".?!…".contains(last) { return 0 }
    return ",;:".contains(last) ? commaCost : wordCost
  }

  private struct Turn {
    let speaker: Int
    var milliseconds: Int
  }

  /// One turn for each run of the same voice, without the pauses in it.
  private static func merged(_ turns: [SpeakerTurn]) -> [Turn] {
    turns.reduce(into: []) { merged, turn in
      let milliseconds = max(turn.endMilliseconds - turn.startMilliseconds, 0)
      if let last = merged.indices.last, merged[last].speaker == turn.speaker {
        merged[last].milliseconds += milliseconds
      } else {
        merged.append(Turn(speaker: turn.speaker, milliseconds: milliseconds))
      }
    }
  }
}

/// Takes the labels a transcript is given to a model with out of what the
/// model wrote. Told not to, it still wrote "waiting for Speaker C" now and
/// then (#92), and nobody was ever called that.
struct SpeakerLabels {
  static let word = "Speaker"

  /// What was said, where "Speaker B" may be real words.
  let segments: [Segment]
  let vietnamese: Bool

  func removed(from text: String) -> String {
    text.replacing(/\bSpeaker (?:[A-Z]|[0-9]+)\b/.wordBoundaryKind(.simple)) { match in
      guard isLabel(match.output) else { return String(match.output) }
      let someone = vietnamese ? "một người" : "someone"
      let before = text[..<match.range.lowerBound].last { !$0.isWhitespace }
      let startsSentence = before.map { ".?!".contains($0) } ?? true
      return startsSentence ? someone.prefix(1).uppercased() + someone.dropFirst() : someone
    }
  }

  func removed(from owner: Owner) -> Owner {
    guard case .named(let name) = owner, removed(from: name) != name else { return owner }
    return .others
  }

  private func isLabel(_ words: Substring) -> Bool {
    !segments.contains { $0.text.localizedCaseInsensitiveContains(words) }
  }
}
