import Foundation
import NoteKit
import SwiftData
import os

/// Correcting a misheard word in a transcript, and the Learned terms it
/// leaves.
extension NotePipeline {
  /// Fixes a word the Engine misheard everywhere in a Note's transcript, and
  /// remembers the right word so later Recordings listen for it. Replaces
  /// whole words only. A transcript that does not contain `heard` is left
  /// alone and nothing is learned: the result is nil. The result undoes it.
  @discardableResult
  public func correct(noteID: UUID, heard: String, meant: String) throws -> WordCorrection? {
    let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let note = try note(noteID), !heard.isEmpty,
      let meant = TranscriptionKeywords.sanitised(meant)
    else { return nil }
    var previousTexts: [Int: String] = [:]
    for index in note.segments.indices {
      let text = note.segments[index].text
      guard let corrected = text.replacingWholeWord(heard, with: meant) else { continue }
      previousTexts[note.segments[index].id] = text
      note.segments[index].text = corrected
    }
    guard !previousTexts.isEmpty else { return nil }
    let previousLearnedAt = try learnedTerm(meant)?.learnedAt
    try learn(meant)
    try modelContext.save()
    log.info("Corrected a word in note \(noteID, privacy: .public)")
    return WordCorrection(
      noteID: noteID, previousTexts: previousTexts, term: meant,
      previousLearnedAt: previousLearnedAt)
  }

  /// Puts back the transcript as it was before `correction`, and the learned
  /// term as it was: forgotten when the correction taught it.
  public func undo(_ correction: WordCorrection) throws {
    guard let note = try note(correction.noteID) else { return }
    for index in note.segments.indices {
      if let text = correction.previousTexts[note.segments[index].id] {
        note.segments[index].text = text
      }
    }
    if let term = try learnedTerm(correction.term) {
      if let previousLearnedAt = correction.previousLearnedAt {
        term.learnedAt = previousLearnedAt
      } else {
        modelContext.delete(term)
      }
    }
    try modelContext.save()
    log.info("Undid a correction in note \(correction.noteID, privacy: .public)")
  }

  /// Adds `term`, or makes an already learned one (in any case) the newest.
  func learn(_ term: String) throws {
    if let known = try learnedTerm(term) {
      known.learnedAt = now()
    } else {
      modelContext.insert(LearnedTerm(text: term, learnedAt: now()))
    }
  }

  /// The learned term that is `term` in any case.
  private func learnedTerm(_ term: String) throws -> LearnedTerm? {
    try modelContext.fetch(FetchDescriptor<LearnedTerm>())
      .first { $0.text.caseInsensitiveCompare(term) == .orderedSame }
  }

  /// The terms the Wearer has corrected, newest first.
  func learnedTerms() throws -> [String] {
    try modelContext.fetch(
      FetchDescriptor<LearnedTerm>(sortBy: [SortDescriptor(\.learnedAt, order: .reverse)])
    ).map(\.text)
  }
}

/// A correction as it was made, so it can be undone: each changed Segment's
/// text before it, and the term it taught.
public struct WordCorrection: Hashable, Sendable {
  public let noteID: UUID
  /// The text before the correction, by Segment ID.
  public let previousTexts: [Int: String]
  /// The right word, as learned.
  public let term: String
  /// When the term was learned before, or nil when this correction taught it.
  public let previousLearnedAt: Date?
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
