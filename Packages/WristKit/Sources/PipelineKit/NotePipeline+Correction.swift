import Foundation
import NoteKit
import SwiftData
import os

/// Correcting a misheard word in a transcript, and the Learned terms it
/// leaves.
extension NotePipeline {
  /// Fixes a word the Engine misheard everywhere the Note says it: its
  /// transcript, title, one-liner, Items, Flagged Marks and Template
  /// sections; and remembers the right word so later Recordings listen for
  /// it. Replaces whole words only. An Item already in Reminders changes
  /// here only: the reminder is the Wearer's now. A transcript that does not
  /// contain `heard` is left alone and nothing is learned: the result is
  /// nil. The result undoes it.
  @discardableResult
  public func correct(noteID: UUID, heard: String, meant: String) throws -> WordCorrection? {
    let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let note = try note(noteID), !heard.isEmpty,
      let meant = TranscriptionKeywords.sanitised(meant),
      let expression = NSRegularExpression.wholeWord(heard)
    else { return nil }
    func fix(_ text: String) -> String? { text.replacingWholeWord(expression, with: meant) }
    var previousTexts: [Int: String] = [:]
    for index in note.segments.indices {
      let text = note.segments[index].text
      guard let corrected = fix(text) else { continue }
      previousTexts[note.segments[index].id] = text
      note.segments[index].text = corrected
    }
    guard !previousTexts.isEmpty else { return nil }
    var previous = NoteWords()
    if let title = fix(note.title) {
      previous.title = note.title
      note.title = title
    }
    if let oneLiner = fix(note.oneLiner) {
      previous.oneLiner = note.oneLiner
      note.oneLiner = oneLiner
    }
    // A heading is the Template's word, not the Recording's.
    let sections = note.sections.map { section in
      NoteSection(heading: section.heading, text: fix(section.text) ?? section.text)
    }
    if sections != note.sections {
      previous.sections = note.sections
      note.sections = sections
    }
    let marks = note.flaggedMarks.map { mark in
      FlaggedMark(summary: fix(mark.summary) ?? mark.summary, evidence: mark.evidence)
    }
    if marks != note.flaggedMarks {
      previous.flaggedMarks = note.flaggedMarks
      note.flaggedMarks = marks
    }
    for item in note.items ?? [] {
      let words = ItemWords(item)
      let corrected = words.map { fix($0) ?? $0 }
      guard corrected != words else { continue }
      previous.items[item.position] = words
      corrected.apply(to: item)
    }
    let previousLearnedAt = try learnedTerm(meant)?.learnedAt
    try learn(meant)
    try modelContext.save()
    log.info("Corrected a word in note \(noteID, privacy: .public)")
    return WordCorrection(
      noteID: noteID, previousTexts: previousTexts, previous: previous, term: meant,
      previousLearnedAt: previousLearnedAt)
  }

  /// Puts back the Note as it was before `correction`, in every place it
  /// changed, and the learned term as it was: forgotten when the correction
  /// taught it.
  public func undo(_ correction: WordCorrection) throws {
    guard let note = try note(correction.noteID) else { return }
    for index in note.segments.indices {
      if let text = correction.previousTexts[note.segments[index].id] {
        note.segments[index].text = text
      }
    }
    let previous = correction.previous
    if let title = previous.title { note.title = title }
    if let oneLiner = previous.oneLiner { note.oneLiner = oneLiner }
    if let sections = previous.sections { note.sections = sections }
    if let marks = previous.flaggedMarks { note.flaggedMarks = marks }
    for item in note.items ?? [] {
      previous.items[item.position]?.apply(to: item)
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

/// A correction as it was made, so it can be undone: what each place it
/// changed said before, and the term it taught.
public struct WordCorrection: Hashable, Sendable {
  public let noteID: UUID
  /// The text before the correction, by Segment ID.
  public let previousTexts: [Int: String]
  /// The rest of the Note before the correction, where it changed.
  let previous: NoteWords
  /// The right word, as learned.
  public let term: String
  /// When the term was learned before, or nil when this correction taught it.
  public let previousLearnedAt: Date?
}

/// What a correction changed outside the transcript, as it was before: nil,
/// or no entry, where it changed nothing.
struct NoteWords: Hashable, Sendable {
  var title: String?
  var oneLiner: String?
  var sections: [NoteSection]?
  var flaggedMarks: [FlaggedMark]?
  /// By Item position.
  var items: [Int: ItemWords] = [:]
}

/// The words of one Item: what the iPhone shows, what the Watch shows, and
/// the quote it cites.
struct ItemWords: Hashable, Sendable {
  var text: String
  var title: String
  var details: String
  var wristText: String
  var quote: String

  init(text: String, title: String, details: String, wristText: String, quote: String) {
    self.text = text
    self.title = title
    self.details = details
    self.wristText = wristText
    self.quote = quote
  }

  init(_ item: Item) {
    self.init(
      text: item.text, title: item.title, details: item.details, wristText: item.wristText,
      quote: item.quote)
  }

  /// Each of the words passed through `transform`.
  func map(_ transform: (String) -> String) -> ItemWords {
    ItemWords(
      text: transform(text), title: transform(title), details: transform(details),
      wristText: transform(wristText), quote: transform(quote))
  }

  func apply(to item: Item) {
    item.text = text
    item.title = title
    item.details = details
    item.wristText = wristText
    item.quote = quote
  }
}

extension String {
  /// This text with every match of `expression` replaced, or nil when there
  /// is none.
  fileprivate func replacingWholeWord(
    _ expression: NSRegularExpression, with replacement: String
  ) -> String? {
    guard expression.matches(in: self) else { return nil }
    return expression.stringByReplacingMatches(
      in: self, range: NSRange(startIndex..., in: self),
      withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
  }
}
