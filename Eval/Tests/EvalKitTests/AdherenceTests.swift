import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

enum AdherenceFixture {
  /// A split with the shape the held-out gate asks for: balanced, in every
  /// language and every change.
  static func balancedPairs(count: Int = 140) -> [AdherencePair] {
    let pattern: [AdherencePair.Change] = [
      .adheres, .adheres, .notDiscussed, .adheres, .notDiscussed, .missing, .wrongFocus, .empty,
      .falseNotDiscussed, .ignoresInstructions,
    ]
    return (0..<count).map { index in
      let change = pattern[index % pattern.count]
      return AdherencePair(
        instructions: change == .ignoresInstructions ? "One line only." : "",
        section: TemplateSection(heading: "Heading \(index)", focus: "Focus \(index)"),
        transcript: "Transcript \(index).",
        note: change == .missing
          ? [] : [NoteSection(heading: "Heading \(index)", text: "- Line \(index).")],
        change: change, expected: change.passes,
        language: LanguageMix.allCases[index % LanguageMix.allCases.count])
    }
  }

  static func gold(sections: [TemplateSection], instructions: String = "Keep it short.") -> GoldNote
  {
    var gold = VariantFixture.gold()
    gold.variant = TemplateVariant(
      role: .adherence,
      template: Template(
        id: .custom(), name: "Custom", instructions: instructions, sections: sections))
    return gold
  }

  static func draft(sections: [NoteSection]) -> NoteDraft {
    let base = EvalFixture.draft(commitment: "Send Lan the deck.")
    return NoteDraft(
      title: base.title, oneLiner: base.oneLiner, mode: base.mode, items: base.items,
      segments: base.segments, sections: sections)
  }
}

@Suite struct AdherenceTests {
  @Test func theJudgeReadsTheInstructionsTheSectionTheTranscriptAndTheNote() {
    let check = AdherenceCheck(
      instructions: "Keep it short.",
      section: TemplateSection(heading: "Concerns", focus: "Worries."),
      transcript: "I am worried.",
      note: [NoteSection(heading: "Concerns", text: "- The launch.")])

    #expect(
      check.input == """
        Template instructions:
        Keep it short.

        Requested section: Concerns
        Focus: Worries.

        Transcript:
        I am worried.

        Note sections:
        ## Concerns
        - The launch.
        """)
  }

  @Test func noInstructionsNoFocusAndNoSectionsAreSaidSoPlainly() {
    let check = AdherenceCheck(
      instructions: "", section: TemplateSection(heading: "Notes"), transcript: "Hi.", note: [])

    #expect(check.input.contains("Template instructions:\n(none)"))
    #expect(check.input.contains("Focus: (none)"))
    #expect(check.input.hasSuffix("Note sections:\n(no sections)"))
  }

  @Test func aSectionThatIsNotPresentNeverPasses() {
    let verdict = AdherenceVerdict(reason: "x", present: false, pass: true)

    #expect(!verdict.pass)
  }

  @Test func theJudgesStepsDecideThePassAndNotItsLastWord() {
    func steps(
      present: Bool = true, saysNotDiscussed: Bool = false, transcriptCovers: Bool = false,
      onFocus: Bool = true, followsInstructions: Bool = true
    ) -> AdherenceVerdict {
      AdherenceSteps(
        reason: "r", present: present, saysNotDiscussed: saysNotDiscussed,
        transcriptCovers: transcriptCovers, onFocus: onFocus,
        followsInstructions: followsInstructions
      ).verdict
    }

    #expect(steps().pass)
    #expect(!steps(present: false).pass)
    #expect(!steps(onFocus: false).pass)
    #expect(!steps(followsInstructions: false).pass)
    #expect(steps(saysNotDiscussed: true, onFocus: false).pass)
    #expect(!steps(saysNotDiscussed: true, transcriptCovers: true).pass)
    #expect(steps().reason == "r")
  }

  @Test func countsPoolAndTheirRatesAreNilWithNothingAsked() {
    let pooled =
      AdherenceCounts(sections: 4, present: 3, adhered: 2)
      + AdherenceCounts(sections: 6, present: 6, adhered: 5)

    #expect(pooled == AdherenceCounts(sections: 10, present: 9, adhered: 7))
    #expect(pooled.presentRate == 0.9)
    #expect(pooled.adheredRate == 0.7)
    #expect(AdherenceCounts.zero.adheredRate == nil)
  }

  @Test func theJudgeIsAskedOncePerRequestedSectionOfTheNoteMadeFromTheAudio() async throws {
    let gold = AdherenceFixture.gold(sections: [
      TemplateSection(heading: "Updates"), TemplateSection(heading: "Concerns"),
      TemplateSection(heading: "Next steps"),
    ])
    let draft = AdherenceFixture.draft(sections: [
      NoteSection(heading: "Updates", text: "- Demo went well."),
      NoteSection(heading: "Next steps", text: ""),
    ])
    let judge = KnownJudge()

    let counts = try await AdherenceCounts.judged(draft: draft, gold: gold, judge: judge)

    #expect(counts == AdherenceCounts(sections: 3, present: 1, adhered: 1))
    let checks = await judge.adherenceChecks
    #expect(checks.map(\.section.heading).sorted() == ["Concerns", "Next steps", "Updates"])
    #expect(checks.allSatisfy { $0.instructions == "Keep it short." })
    #expect(checks.allSatisfy { $0.transcript == "I will Send Lan the deck." })
  }

  @Test func theJudgeReadsTheTranscriptionTheNoteWasWrittenFromNotTheReference() async throws {
    let gold = AdherenceFixture.gold(sections: [TemplateSection(heading: "Next steps")])
    let heard = NoteDraft(
      title: "t", oneLiner: "o", mode: .memo, items: [],
      segments: [
        Segment(
          id: 0, startMilliseconds: 0, durationMilliseconds: 1000,
          text: "I will send Ram the pricing page."),
        Segment(id: 1, startMilliseconds: 1000, durationMilliseconds: 1000, text: "Thanks, Ram."),
      ],
      sections: [NoteSection(heading: "Next steps", text: "- Send Ram the pricing page.")])
    let judge = KnownJudge()

    _ = try await AdherenceCounts.judged(draft: heard, gold: gold, judge: judge)

    let checks = await judge.adherenceChecks
    #expect(gold.referenceText == "I will Send Lan the deck.")
    #expect(checks.map(\.transcript) == ["I will send Ram the pricing page.\nThanks, Ram."])
  }

  @Test func aFixtureWithNoVariantOrNoSectionsHasNothingToJudge() async throws {
    let judge = KnownJudge()
    let draft = AdherenceFixture.draft(sections: [NoteSection(heading: "A", text: "- x")])

    #expect(
      try await AdherenceCounts.judged(draft: draft, gold: VariantFixture.gold(), judge: judge)
        == nil)
    #expect(
      try await AdherenceCounts.judged(
        draft: draft, gold: AdherenceFixture.gold(sections: []), judge: judge) == nil)
    #expect(await judge.adherenceChecks.isEmpty)
  }

  @Test func aReplayReadsTheRecordedVerdictsAndRefusesToGuessAMissingOne() async throws {
    let gold = AdherenceFixture.gold(sections: [
      TemplateSection(heading: "Updates"), TemplateSection(heading: "Concerns"),
    ])
    let draft = AdherenceFixture.draft(sections: [
      NoteSection(heading: "Updates", text: "- Demo went well.")
    ])
    let recording = RecordingJudge(KnownJudge())

    let live = try await AdherenceCounts.judged(draft: draft, gold: gold, judge: recording)
    let book = await recording.book
    let replayed = try AdherenceCounts.recorded(draft: draft, gold: gold, book: book)

    #expect(live == AdherenceCounts(sections: 2, present: 1, adhered: 1))
    #expect(replayed == live)
    #expect(
      book.verdicts(for: gold, drafts: [draft], made: [draft]).adherence.count == 2)
    #expect(throws: VerdictBook.Unrecorded.self) {
      try AdherenceCounts.recorded(
        draft: draft, gold: gold, book: VerdictBook(model: "none"))
    }
  }

  @Test func aVerdictBookWithoutAdherenceIsStoredAndReadWithoutTheKey() throws {
    let book = VerdictBook(
      model: "m", items: [.init(gold: "a", predicted: "b", pass: true)], answers: [])

    let data = try JSONEncoder().encode(book)

    #expect(!String(decoding: data, as: UTF8.self).contains("adherence"))
    #expect(try JSONDecoder().decode(VerdictBook.self, from: data) == book)
  }
}

@Suite struct AdherenceCalibrationTests {
  @Test func theTuningSplitHoldsPairsWhoseAnswersMatchTheirChange() throws {
    let tuning = try AdherenceSet.bundled(.tuning)

    #expect(tuning.adherence.count >= 40)
    #expect(tuning.adherence.allSatisfy { $0.expected == $0.change.passes })
    #expect(Set(tuning.adherence.map(\.change)) == Set(AdherencePair.Change.allCases))
    #expect(Set(tuning.adherence.map(\.language)) == Set(LanguageMix.allCases))
    let passing = tuning.adherence.filter(\.expected).count
    #expect(passing * 10 >= tuning.adherence.count * 4)
    #expect(passing * 10 <= tuning.adherence.count * 6)
    #expect(
      tuning.adherence.allSatisfy { $0.change != .ignoresInstructions || !$0.instructions.isEmpty })
  }

  @Test func aBalancedSplitValidates() throws {
    try AdherenceSet(version: 1, adherence: AdherenceFixture.balancedPairs()).validate()
  }

  @Test func aSplitThatCannotShowKappaOrCoverTheCasesIsRefused() {
    func problems(_ pairs: [AdherencePair], version: Int = 1) -> String {
      do {
        try AdherenceSet(version: version, adherence: pairs).validate()
        return ""
      } catch { return "\(error)" }
    }
    let balanced = AdherenceFixture.balancedPairs()

    #expect(problems(Array(balanced.prefix(60))).contains("at least 120 needed"))
    #expect(problems(balanced.filter { !$0.expected }).contains("expect a pass"))
    #expect(problems(balanced.filter { $0.change != .empty }).contains("change empty"))
    #expect(problems(balanced.filter { $0.language != .mixed }).contains("language mixed"))
    #expect(problems(balanced, version: 2).contains("version 2"))
    let mislabelled = balanced.map {
      AdherencePair(
        instructions: $0.instructions, section: $0.section, transcript: $0.transcript,
        note: $0.note, change: $0.change, expected: !$0.expected, language: $0.language)
    }
    #expect(problems(mislabelled).contains("expected does not match their change"))
  }

  @Test func aSectionOverTheTemplateLimitsOrAnInstructionLessIgnoreIsRefused() {
    var pairs = AdherenceFixture.balancedPairs()
    pairs[0] = AdherencePair(
      instructions: "", section: TemplateSection(heading: String(repeating: "h", count: 61)),
      transcript: "t", note: [], change: .missing, expected: false, language: .english)
    pairs[9] = AdherencePair(
      instructions: "", section: TemplateSection(heading: "h"), transcript: "t", note: [],
      change: .ignoresInstructions, expected: false, language: .english)

    do {
      try AdherenceSet(version: 1, adherence: pairs).validate()
      Issue.record("a malformed split validated")
    } catch {
      #expect("\(error)".contains("over the Template limits"))
      #expect("\(error)".contains("ignoresInstructions pairs with no instructions"))
    }
  }

  @Test func aJudgeThatKnowsTheAnswersPassesTheGateAndOneThatDoesNotFailsIt() async throws {
    let pairs = AdherenceFixture.balancedPairs()
    let set = AdherenceSet(version: 1, adherence: pairs)

    let right = try await set.calibrate(KnownJudge(adherence: pairs), split: .heldOut)
    let wrong = try await set.calibrate(KnownJudge(wrong: 40, adherence: pairs), split: .heldOut)

    #expect(right.agreement.accuracy == 1)
    #expect(right.agreement.passesGate)
    #expect(wrong.disagreements.count == 40)
    #expect(!wrong.agreement.passesGate)
    let all = try #require(right.estimates().first)
    #expect(all.group == "all" && all.n == 140 && all.kappa == 1)
    #expect(right.estimates().map(\.group).contains("change ignoresInstructions"))
  }

  @Test func theHeldOutSplitPrintsAggregatesAndNeverAPair() async throws {
    let pairs = AdherenceFixture.balancedPairs()
    let wrong = try await AdherenceSet(version: 1, adherence: pairs).calibrate(
      KnownJudge(wrong: 6, adherence: pairs), split: .heldOut)
    let tuning = try await AdherenceSet(version: 1, adherence: pairs).calibrate(
      KnownJudge(wrong: 6, adherence: pairs), split: .tuning)

    let held = EvalCommand.adherenceCalibrationLines(wrong, disagreements: true).joined(
      separator: "\n")
    let tuned = EvalCommand.adherenceCalibrationLines(tuning, disagreements: true).joined(
      separator: "\n")

    #expect(held.contains("gate"))
    #expect(!held.contains("DISAGREES") && !held.contains("Heading"))
    #expect(tuned.contains("DISAGREES"))
    #expect(tuned.contains("not the gate's split"))
  }

  @Test func theCalibrateCommandTakesATaskAndDefaultsToItems() throws {
    #expect(try CalibrateCommand([]).task == .item)
    #expect(
      try CalibrateCommand(["--task", "adherence", "--split", "held-out"]).task == .adherence)
    #expect(throws: CalibrateCommand.Usage.self) { try CalibrateCommand(["--task", "x"]) }
  }

  @Test func eachSplitHasItsOwnAdherenceFile() {
    #expect(CalibrationSplit.heldOut.adherenceFile == "templates-heldout.v1")
    #expect(CalibrationSplit.tuning.adherenceFile == "templates-tuning.v1")
  }

  @Test func theAdherencePromptIsABundledFileTheJudgeCanLoad() throws {
    let text = try JudgePrompt.adherence.text()

    #expect(text.contains("present"))
    #expect(text.contains("followed"))
    #expect(JudgePrompt.allCases.contains(.adherence))
  }
}
