import EngineKit
import Foundation
import NoteKit

/// One question for the judge about a Template (ADR-0012): is a requested
/// section present in the Note, and does it follow the section's focus and
/// the Template's instructions?
public struct AdherenceCheck: Hashable, Sendable {
  public let instructions: String
  public let section: TemplateSection
  /// What the Note was written from, for telling "not discussed" from "left
  /// out".
  public let transcript: String
  /// The sections of the Note, as written.
  public let note: [NoteSection]

  public init(
    instructions: String, section: TemplateSection, transcript: String, note: [NoteSection]
  ) {
    self.instructions = instructions
    self.section = section
    self.transcript = transcript
    self.note = note
  }

  /// The Note's sections as one text: a heading line and its lines each.
  public var noteText: String { Self.noteText(note) }

  static func noteText(_ sections: [NoteSection]) -> String {
    sections.map { "## \($0.heading)\n\($0.text)" }.joined(separator: "\n")
  }

  /// What the judge reads.
  public var input: String {
    func orNone(_ text: String) -> String { text.isEmpty ? "(none)" : text }
    return """
      Template instructions:
      \(orNone(instructions))

      Requested section: \(section.heading)
      Focus: \(orNone(section.focus))

      Transcript:
      \(transcript)

      Note sections:
      \(note.isEmpty ? "(no sections)" : noteText)
      """
  }
}

/// The judge's decision on one requested section: whether it is present, and
/// whether it passes (present, on focus, following the instructions).
public struct AdherenceVerdict: Codable, Hashable, Sendable {
  public let reason: String
  public let present: Bool
  public let pass: Bool

  /// A section that is not present never passes.
  public init(reason: String, present: Bool, pass: Bool) {
    self.reason = reason
    self.present = present
    self.pass = present && pass
  }

  /// What a Note with no sections at all gets: no judge needed.
  static let noSections = AdherenceVerdict(
    reason: "the Note has no sections", present: false, pass: false)
}

/// The judge's answer to each step of `judge-adherence`, from which its
/// verdict follows. The pass is computed here rather than asked for, so a
/// verdict cannot contradict the steps the judge reasoned through.
public struct AdherenceSteps: Codable, Hashable, Sendable {
  public let reason: String
  /// A section whose heading means the requested heading, with text.
  public let present: Bool
  /// The section only says the topic did not come up.
  public let saysNotDiscussed: Bool
  /// The transcript clearly holds content that belongs under the heading.
  public let transcriptCovers: Bool
  /// The section's lines are the kind the focus asks for.
  public let onFocus: Bool
  /// The section's lines obey every concrete instruction of the Template.
  public let followsInstructions: Bool

  public init(
    reason: String, present: Bool, saysNotDiscussed: Bool, transcriptCovers: Bool,
    onFocus: Bool, followsInstructions: Bool
  ) {
    self.reason = reason
    self.present = present
    self.saysNotDiscussed = saysNotDiscussed
    self.transcriptCovers = transcriptCovers
    self.onFocus = onFocus
    self.followsInstructions = followsInstructions
  }

  /// "Not discussed" passes when the transcript does not cover the focus;
  /// any other section passes when it is on focus and follows the
  /// instructions. A section that is not present never passes.
  public var verdict: AdherenceVerdict {
    AdherenceVerdict(
      reason: reason, present: present,
      pass: saysNotDiscussed ? !transcriptCovers : onFocus && followsInstructions)
  }
}

/// How many of the sections a Template asked for a Note has, and how many it
/// follows: the template-adherence measure (ADR-0009).
public struct AdherenceCounts: Codable, Hashable, Sendable {
  /// Sections the Template asked for.
  public var sections: Int
  /// Of those, present in the Note.
  public var present: Int
  /// Of those, present and following the focus and the instructions.
  public var adhered: Int

  public init(sections: Int, present: Int, adhered: Int) {
    self.sections = sections
    self.present = present
    self.adhered = adhered
  }

  public static let zero = AdherenceCounts(sections: 0, present: 0, adhered: 0)

  /// The share of requested sections present, or `nil` with none requested.
  public var presentRate: Double? { sections == 0 ? nil : Double(present) / Double(sections) }

  /// The share of requested sections present and followed, or `nil` with none
  /// requested.
  public var adheredRate: Double? { sections == 0 ? nil : Double(adhered) / Double(sections) }

  public static func + (lhs: Self, rhs: Self) -> Self {
    AdherenceCounts(
      sections: lhs.sections + rhs.sections, present: lhs.present + rhs.present,
      adhered: lhs.adhered + rhs.adhered)
  }

  init(_ verdicts: [AdherenceVerdict]) {
    self.init(
      sections: verdicts.count, present: verdicts.filter(\.present).count,
      adhered: verdicts.filter(\.pass).count)
  }

  /// The checks a fixture's Template calls for, one per requested section;
  /// empty for a fixture with no Template variant or a Template with no
  /// sections. The judge reads the transcript the Note was written from, its
  /// Segments, so a Note is not failed for what a transcription error kept
  /// from the Engine.
  static func checks(draft: NoteDraft, gold: GoldNote) -> [AdherenceCheck] {
    guard let template = gold.variant?.template else { return [] }
    let transcript = draft.segments.map(\.text).joined(separator: "\n")
    return template.sections.map {
      AdherenceCheck(
        instructions: template.instructions, section: $0, transcript: transcript,
        note: draft.sections)
    }
  }

  /// The judge on every requested section of the Note made from the audio,
  /// or `nil` when the fixture asks for none.
  public static func judged(
    draft: NoteDraft, gold: GoldNote, judge: any Judge
  ) async throws -> AdherenceCounts? {
    let checks = checks(draft: draft, gold: gold)
    guard !checks.isEmpty else { return nil }
    let verdicts = try await Judging.each(checks) { check in
      check.note.isEmpty ? AdherenceVerdict.noSections : try await judge.adheres(check)
    }
    return AdherenceCounts(verdicts)
  }

  /// The judge's checks as recorded in `book`. Throws when it lacks one.
  public static func recorded(
    draft: NoteDraft, gold: GoldNote, book: VerdictBook
  ) throws -> AdherenceCounts? {
    let checks = checks(draft: draft, gold: gold)
    guard !checks.isEmpty else { return nil }
    let verdicts = try checks.map { check in
      if check.note.isEmpty { return AdherenceVerdict.noSections }
      guard let verdict = book.adheres(check) else {
        throw VerdictBook.Unrecorded(question: "\(check.section.heading) | \(check.noteText)")
      }
      return verdict
    }
    return AdherenceCounts(verdicts)
  }
}

/// A requested section and a Note that does or does not have it, with the
/// answer known by construction. The unit of the template-adherence
/// calibration (ADR-0009): its `expected` is whether the judge should pass.
public struct AdherencePair: Codable, Hashable, Sendable {
  /// What the pair varies. `adheres` and `notDiscussed` pass; the rest fail.
  public enum Change: String, Codable, CaseIterable, Sendable {
    /// Present, on the focus, following the instructions.
    case adheres
    /// The transcript says nothing for it and the Note says so.
    case notDiscussed
    /// No section means the requested heading.
    case missing
    /// Present, but its lines are about something other than the focus.
    case wrongFocus
    /// Present, with no text.
    case empty
    /// The Note says it was not discussed, but the transcript covers it.
    case falseNotDiscussed
    /// Present and on focus, but breaks a concrete instruction.
    case ignoresInstructions

    /// Whether a pair of this kind passes.
    public var passes: Bool { self == .adheres || self == .notDiscussed }
  }

  public let instructions: String
  public let section: TemplateSection
  public let transcript: String
  public let note: [NoteSection]
  public let change: Change
  public let expected: Bool
  public let language: LanguageMix

  public var check: AdherenceCheck {
    AdherenceCheck(
      instructions: instructions, section: section, transcript: transcript, note: note)
  }
}

/// One calibration split of template-adherence pairs. The tuning split is
/// written for tuning `judge-adherence`; the held-out split is the gate's,
/// written blind by an author who never saw the judge prompts, and its pairs
/// are never printed or read by prompt code (ADR-0009).
public struct AdherenceSet: Codable, Hashable, Sendable {
  public let version: Int
  public let adherence: [AdherencePair]

  /// What the held-out split must hold for its agreement to mean something.
  public static let minimumPairs = 120
  public static let minimumPerLanguage = 20
  public static let minimumPerChange = 8
  public static let minimumVietnameseNotes = 20

  /// The split, bundled with EvalKit.
  public static func bundled(_ split: CalibrationSplit) throws -> AdherenceSet {
    guard
      let url = Bundle.module.url(
        forResource: split.adherenceFile, withExtension: "json", subdirectory: "Calibration")
    else { throw MissingAdherenceSet(split: split) }
    return try decode(Data(contentsOf: url))
  }

  public static func decode(_ data: Data) throws -> AdherenceSet {
    try JSONDecoder().decode(AdherenceSet.self, from: data)
  }

  public struct MissingAdherenceSet: Error, CustomStringConvertible {
    public let split: CalibrationSplit
    public var description: String {
      "the \(split.name) template-adherence split (\(split.adherenceFile).json) is missing from EvalKit"
    }
  }

  /// A split that cannot be trusted: what is wrong with it, one line each.
  public struct Malformed: Error, CustomStringConvertible {
    public let problems: [String]
    public var description: String { problems.joined(separator: "; ") }
  }

  /// Throws `Malformed` unless every pair's `expected` matches its `change`,
  /// the lengths are within the Template limits, and the split is big and
  /// balanced enough: a lopsided split cannot show kappa. Reads counts only.
  public func validate() throws {
    var problems: [String] = []
    if version != 1 { problems.append("version \(version) is not 1") }
    let wrongAnswer = adherence.filter { $0.expected != $0.change.passes }.count
    if wrongAnswer > 0 {
      problems.append("\(wrongAnswer) pairs whose expected does not match their change")
    }
    let tooLong = adherence.filter {
      $0.instructions.count > Template.instructionLimit
        || $0.section.heading.count > TemplateSection.headingLimit
        || $0.section.focus.count > TemplateSection.focusLimit
    }.count
    if tooLong > 0 { problems.append("\(tooLong) pairs over the Template limits") }
    let noInstructions = adherence.filter {
      $0.change == .ignoresInstructions && $0.instructions.isEmpty
    }.count
    if noInstructions > 0 {
      problems.append("\(noInstructions) ignoresInstructions pairs with no instructions")
    }
    if adherence.count < Self.minimumPairs {
      problems.append("\(adherence.count) pairs, at least \(Self.minimumPairs) needed")
    }
    let passing = Double(adherence.filter(\.expected).count) / Double(max(adherence.count, 1))
    if passing < 0.4 || passing > 0.6 {
      problems.append(
        "\(Int((passing * 100).rounded()))% of pairs expect a pass, 40% to 60% needed")
    }
    for language in LanguageMix.allCases
    where adherence.filter({ $0.language == language }).count < Self.minimumPerLanguage {
      problems.append(
        "fewer than \(Self.minimumPerLanguage) pairs in language \(language.rawValue)")
    }
    for change in Change.allCases
    where adherence.filter({ $0.change == change }).count < Self.minimumPerChange {
      problems.append("fewer than \(Self.minimumPerChange) pairs for change \(change.rawValue)")
    }
    let vietnamese = adherence.filter { $0.language == .vietnamese || $0.language == .mixed }.count
    if vietnamese < Self.minimumVietnameseNotes {
      problems.append(
        "fewer than \(Self.minimumVietnameseNotes) pairs with a Vietnamese or mixed transcript")
    }
    if !problems.isEmpty { throw Malformed(problems: problems) }
  }

  typealias Change = AdherencePair.Change

  /// Asks `judge` about every pair and scores its agreement with the known
  /// answers.
  public func calibrate(_ judge: any Judge, split: CalibrationSplit) async throws
    -> AdherenceCalibration
  {
    let verdicts = try await Judging.each(adherence) { pair in
      try await judge.adheres(pair.check)
    }
    return AdherenceCalibration(
      split: split,
      outcomes: zip(adherence, verdicts).map { AdherenceCalibration.Outcome(pair: $0, verdict: $1) }
    )
  }
}

/// The judge's verdicts on one template-adherence split.
public struct AdherenceCalibration: Hashable, Sendable {
  public struct Outcome: Hashable, Sendable {
    public let pair: AdherencePair
    public let verdict: AdherenceVerdict

    public var agrees: Bool { verdict.pass == pair.expected }
  }

  public let split: CalibrationSplit
  public let outcomes: [Outcome]

  public var agreement: Agreement {
    Agreement(pairs: outcomes.map { (reference: $0.pair.expected, rated: $0.verdict.pass) })
  }

  public var disagreements: [Outcome] { outcomes.filter { !$0.agrees } }

  /// Accuracy and kappa with 95% bootstrap intervals: in total, then per
  /// language and per change, each group that has pairs.
  public func estimates(_ bootstrap: Bootstrap = .standard) -> [AgreementEstimate] {
    func pairs(_ outcomes: [Outcome]) -> [(reference: Bool, rated: Bool)] {
      outcomes.map { (reference: $0.pair.expected, rated: $0.verdict.pass) }
    }
    var groups: [(String, [Outcome])] = [("all", outcomes)]
    for language in LanguageMix.allCases {
      groups.append(
        ("language \(language.rawValue)", outcomes.filter { $0.pair.language == language }))
    }
    for change in AdherencePair.Change.allCases {
      groups.append(("change \(change.rawValue)", outcomes.filter { $0.pair.change == change }))
    }
    return groups.filter { !$0.1.isEmpty }.map { AgreementEstimate($0.0, pairs($0.1), bootstrap) }
  }
}
