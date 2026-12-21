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
    guard let note = try note(noteID),
      let meant = TranscriptionKeywords.sanitised(meant),
      let plan = note.correctionPlan(heard: heard, meant: meant)
    else { return nil }
    var previousTexts: [Int: String] = [:]
    for index in note.segments.indices {
      guard let corrected = plan.segments[note.segments[index].id] else { continue }
      previousTexts[note.segments[index].id] = note.segments[index].text
      note.segments[index].text = corrected
    }
    var previous = NoteWords()
    if let title = plan.title {
      previous.title = note.title
      note.title = title
    }
    if let oneLiner = plan.oneLiner {
      previous.oneLiner = note.oneLiner
      note.oneLiner = oneLiner
    }
    if let sections = plan.sections {
      previous.sections = note.sections
      note.sections = sections
    }
    if let marks = plan.flaggedMarks {
      previous.flaggedMarks = note.flaggedMarks
      note.flaggedMarks = marks
    }
    for item in note.items ?? [] {
      guard let corrected = plan.items[item.position] else { continue }
      previous.items[item.position] = ItemWords(item)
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

  func apply(to item: Item) {
    item.text = text
    item.title = title
    item.details = details
    item.wristText = wristText
    item.quote = quote
  }
}

extension Note {
  /// How many matches of `heard` correcting it changes, as the Note shows
  /// them: in the transcript, the title, the one-liner, the Template
  /// sections, the Flagged Marks, and each Item's words on the iPhone (a
  /// to-do's title and details, any other Item's sentence). Counted by the
  /// same plan `NotePipeline.correct` applies; 0 when the transcript does not
  /// say it, since a correction then changes nothing.
  public func correctionMatches(of heard: String) -> Int {
    correctionPlan(heard: heard, meant: heard)?.matches ?? 0
  }

  /// What correcting `heard` to `meant` makes of every place the Note says
  /// it, whole words only; nil when the transcript does not say it.
  fileprivate func correctionPlan(heard: String, meant: String) -> CorrectionPlan? {
    let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let expression = NSRegularExpression.wholeWord(heard) else { return nil }
    let template = NSRegularExpression.escapedTemplate(for: meant)
    var plan = CorrectionPlan()
    /// The text corrected, or nil when it has no match; its matches count
    /// when the Note shows the text on the iPhone.
    func fix(_ text: String, shown: Bool = true) -> String? {
      let range = NSRange(text.startIndex..., in: text)
      let matches = expression.numberOfMatches(in: text, range: range)
      guard matches > 0 else { return nil }
      if shown { plan.matches += matches }
      return expression.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
    for segment in segments {
      if let corrected = fix(segment.text) { plan.segments[segment.id] = corrected }
    }
    guard !plan.segments.isEmpty else { return nil }
    plan.title = fix(title)
    plan.oneLiner = fix(oneLiner)
    // A heading is the Template's word, not the Recording's.
    let sections = sections.map { section in
      NoteSection(heading: section.heading, text: fix(section.text) ?? section.text)
    }
    if sections != self.sections { plan.sections = sections }
    let marks = flaggedMarks.map { mark in
      FlaggedMark(summary: fix(mark.summary) ?? mark.summary, evidence: mark.evidence)
    }
    if marks != flaggedMarks { plan.flaggedMarks = marks }
    for item in items ?? [] {
      let words = ItemWords(item)
      // What the iPhone shows of it: a to-do's title (its sentence while
      // untitled) and details; any other Item's sentence.
      let showsTitle = item.kind.isToDo && !item.title.isEmpty
      let corrected = ItemWords(
        text: fix(words.text, shown: !showsTitle) ?? words.text,
        title: fix(words.title, shown: showsTitle) ?? words.title,
        details: fix(words.details, shown: item.kind.isToDo) ?? words.details,
        wristText: fix(words.wristText, shown: false) ?? words.wristText,
        quote: fix(words.quote, shown: false) ?? words.quote)
      if corrected != words { plan.items[item.position] = corrected }
    }
    return plan
  }
}

/// A correction worked out before it is applied: each place's corrected
/// words, nil or no entry where it changes nothing, and how many matches the
/// Wearer sees change.
private struct CorrectionPlan {
  /// By Segment ID.
  var segments: [Int: String] = [:]
  var title: String?
  var oneLiner: String?
  var sections: [NoteSection]?
  var flaggedMarks: [FlaggedMark]?
  /// By Item position.
  var items: [Int: ItemWords] = [:]
  var matches = 0
}
