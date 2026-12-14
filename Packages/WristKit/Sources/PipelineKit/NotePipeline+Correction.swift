import Foundation
import NoteKit
import SwiftData
import os

/// Correcting a misheard word in a transcript, and the Learned terms it
/// leaves.
extension NotePipeline {
  /// Fixes a word the Engine misheard in one Segment of a Note's transcript,
  /// and remembers the right word so later Recordings listen for it. Replaces
  /// whole words only. A Segment that does not contain `heard` is left alone
  /// and nothing is learned.
  public func correct(noteID: UUID, segmentID: Int, heard: String, meant: String) throws {
    let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let note = try note(noteID), !heard.isEmpty,
      let meant = TranscriptionKeywords.sanitised(meant),
      let index = note.segments.firstIndex(where: { $0.id == segmentID }),
      let corrected = note.segments[index].text.replacingWholeWord(heard, with: meant)
    else { return }
    note.segments[index].text = corrected
    try learn(meant)
    try modelContext.save()
    log.info("Corrected a word in note \(noteID, privacy: .public)")
  }

  /// Adds `term`, or makes an already learned one (in any case) the newest.
  func learn(_ term: String) throws {
    let known = try modelContext.fetch(FetchDescriptor<LearnedTerm>())
      .first { $0.text.caseInsensitiveCompare(term) == .orderedSame }
    if let known {
      known.learnedAt = now()
    } else {
      modelContext.insert(LearnedTerm(text: term, learnedAt: now()))
    }
  }

  /// The terms the Wearer has corrected, newest first.
  func learnedTerms() throws -> [String] {
    try modelContext.fetch(
      FetchDescriptor<LearnedTerm>(sortBy: [SortDescriptor(\.learnedAt, order: .reverse)])
    ).map(\.text)
  }
}

extension String {
  /// This text with every whole-word occurrence of `word` replaced, or nil
  /// when there is none. A word is whole when no letter or digit touches it.
  fileprivate func replacingWholeWord(_ word: String, with replacement: String) -> String? {
    guard let expression = NSRegularExpression.wholeWord(word), expression.matches(in: self)
    else { return nil }
    return expression.stringByReplacingMatches(
      in: self, range: NSRange(startIndex..., in: self),
      withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
  }
}
