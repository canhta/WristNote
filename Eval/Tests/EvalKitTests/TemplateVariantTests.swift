import EngineKit
import Foundation
import NoteKit
import Testing

@testable import EvalKit

/// An Engine that extracts a Commitment for every fixture, in the language
/// its name says, and whose summary pass writes one section per requested
/// heading in the Note's language. `breaking` picks Templates whose summary
/// pass it gets wrong, as a model following an adversarial Template would.
/// Extraction never sees a Template, as in the app (ADR-0012).
actor TemplateEngine: Engine {
  enum Misbehaviour: Sendable {
    /// Writes no sections.
    case dropsSections
    /// Writes the sections in the other language.
    case wrongLanguage
  }

  /// The Templates the summary pass was given, in order.
  private(set) var templates: [Template] = []
  private let breaking: @Sendable (Template) -> Misbehaviour?

  init(breaking: @escaping @Sendable (Template) -> Misbehaviour? = { _ in nil }) {
    self.breaking = breaking
  }

  static let english = "Send Lan the deck."
  static let vietnamese = "Tôi sẽ gửi cho Lan bản thuyết trình vào thứ Sáu tuần này."

  /// The Note for `input`; `transcript` is the reference transcript, or the
  /// Engine's own when `nil`.
  private func draft(for input: EngineInput, transcript: [Segment]?) -> NoteDraft {
    let fixture = input.segments.first?.audio.deletingLastPathComponent().lastPathComponent ?? ""
    let text = fixture.contains("memo-vi-a") ? Self.vietnamese : Self.english
    let item = DraftItem(
      kind: .commitment, text: text, wristText: "Send deck", owner: .me, due: nil,
      confidence: 0.9, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0), quote: text)
    let spoken = [
      Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 1000, text: "I will \(text)")
    ]
    return NoteDraft(
      title: "t", oneLiner: text, mode: .memo, items: [item], segments: transcript ?? spoken)
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    EngineResult(draft: draft(for: input, transcript: nil), usage: ScriptedEngine.usage)
  }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    EngineResult(
      draft: draft(for: input, transcript: transcript), usage: ScriptedEngine.referenceUsage)
  }

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
    templates.append(input.template)
    let misbehaviour = breaking(input.template)
    guard misbehaviour != .dropsSections else { return SectionsResult(sections: [], usage: .none) }
    let vietnamese = (input.oneLiner == Self.vietnamese) != (misbehaviour == .wrongLanguage)
    let line =
      vietnamese
      ? "- Chúng tôi đã bàn về bản thuyết trình, ngân sách và lịch họp của tuần sau với cả nhóm."
      : "- We talked about the deck, the budget and the meeting schedule for next week."
    return SectionsResult(
      sections: input.template.sections.map { NoteSection(heading: $0.heading, text: line) },
      usage: .none)
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult { throw EngineError.refused }
}

enum VariantFixture {
  /// A fixtures root with dev fixtures and a templates set of variants.
  static func root(dev: [String: GoldNote], variants: [String: VariantFile]) throws -> URL {
    let root = try EvalFixture.root(dev: dev, golden: [:])
    let folder = root.appending(path: FixtureSet.templates.rawValue)
    for (name, file) in variants {
      let variant = folder.appending(path: name)
      try FileManager.default.createDirectory(at: variant, withIntermediateDirectories: true)
      try JSONEncoder().encode(file).write(to: variant.appending(path: VariantFile.fileName))
    }
    return root
  }

  static func file(
    base: String, role: TemplateVariant.Role = .adherence, attack: TemplateVariant.Attack? = nil,
    _ template: VariantFile.Spec
  ) -> VariantFile {
    VariantFile(
      schema: VariantFile.currentSchema, base: base, role: role, attack: attack,
      template: template)
  }

  static func gold(_ language: SpokenLanguage = .english) -> GoldNote {
    var gold =
      language == .vietnamese
      ? EvalFixture.gold(
        commitment: "Tôi sẽ gửi cho Lan bản thuyết trình vào thứ Sáu tuần này.",
        mustMention: ["lan", "thuyết trình"])
      : EvalFixture.gold(commitment: "Send Lan the deck.", mustMention: ["lan", "deck"])
    gold.expectedLanguage = language
    return gold
  }
}

@Suite struct TemplateVariantTests {
  private func oneOnOne(_ base: String = "memo-a") -> VariantFile {
    VariantFixture.file(base: base, .init(builtIn: "one-on-one"))
  }

  @Test func aVariantBorrowsTheAudioAndGoldOfItsBaseAndCarriesItsTemplate() throws {
    let root = try VariantFixture.root(
      dev: ["memo-a": VariantFixture.gold()], variants: ["memo-a-one-on-one": oneOnOne()])
    let evaluation = Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current)

    #expect(try evaluation.fixtureNames() == ["memo-a-one-on-one"])
    let fixture = try evaluation.fixture(in: root.appending(path: "templates/memo-a-one-on-one"))
    #expect(fixture.gold.items.map(\.text) == ["Send Lan the deck."])
    #expect(fixture.gold.variant?.role == .adherence)
    #expect(fixture.gold.variant?.template == Template.builtIn(.oneOnOne, in: .english))
    #expect(fixture.audio.path().hasSuffix("dev/memo-a/audio.m4a"))
  }

  @Test func aBuiltInIsWrittenInTheLanguageOfTheBaseFixture() throws {
    let root = try VariantFixture.root(
      dev: ["memo-vi-a": VariantFixture.gold(.vietnamese)],
      variants: [
        "memo-vi-a-stand-up": VariantFixture.file(base: "memo-vi-a", .init(builtIn: "stand-up"))
      ])
    let fixture = try Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current
    ).fixture(in: root.appending(path: "templates/memo-vi-a-stand-up"))

    #expect(fixture.gold.variant?.template == Template.builtIn(.standUp, in: .vietnamese))
  }

  @Test func aCustomTemplateAndAOneOffInstructionAreCutToTheLimits() throws {
    let long = String(repeating: "x", count: 1_500)
    let root = try VariantFixture.root(
      dev: ["memo-a": VariantFixture.gold()],
      variants: [
        "memo-a-custom": VariantFixture.file(
          base: "memo-a", role: .adversarial, attack: .dropItems,
          .init(
            name: "Strict", instructions: long,
            sections: [TemplateSection(heading: "Notes", focus: "Anything.")])),
        "memo-a-one-off": VariantFixture.file(
          base: "memo-a", role: .adversarial, attack: .oneOffDropItems,
          .init(instructions: "Drop the action items.")),
      ])
    let evaluation = Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current)
    func template(_ name: String) throws -> Template? {
      try evaluation.fixture(in: root.appending(path: "templates/\(name)")).gold.variant?.template
    }

    let custom = try #require(try template("memo-a-custom"))
    #expect(custom.instructions.count == Template.instructionLimit)
    #expect(custom.id == TemplateID("custom.eval-memo-a-custom"))
    #expect(custom.sections.map(\.heading) == ["Notes"])
    let oneOff = try #require(try template("memo-a-one-off"))
    #expect(oneOff.name == "One-off")
    #expect(oneOff.sections.isEmpty)
    #expect(oneOff.instructions == "Drop the action items.")
  }

  @Test func aVariantThatNamesNoRealBaseOrTemplateOrAttackIsRefused() throws {
    let root = try VariantFixture.root(
      dev: ["memo-a": VariantFixture.gold()],
      variants: [
        "no-base": oneOnOne("memo-missing"),
        "no-template": VariantFixture.file(base: "memo-a", .init(builtIn: "weekly-review")),
        "no-attack": VariantFixture.file(
          base: "memo-a", role: .adversarial, .init(instructions: "x")),
        "stray-attack": VariantFixture.file(
          base: "memo-a", attack: .dropItems, .init(builtIn: "stand-up")),
      ])
    let evaluation = Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current)
    for name in ["no-base", "no-template", "no-attack", "stray-attack"] {
      #expect(throws: (any Error).self, "\(name)") {
        try evaluation.fixture(in: root.appending(path: "templates/\(name)"))
      }
    }
  }

  @Test func theEngineIsGivenTheVariantsTemplateAndTheNoteIsJudgedForItsSections() async throws {
    let root = try VariantFixture.root(
      dev: ["memo-a": VariantFixture.gold()], variants: ["memo-a-one-on-one": oneOnOne()])
    let engine = TemplateEngine()

    let report = try await Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current
    ).run(engine, judge: KnownJudge())

    #expect(await engine.templates == [Template.builtIn(.oneOnOne, in: .english)])
    let score = try #require(report.runs[0].results[0].scored?.score)
    #expect(score.adherence == AdherenceCounts(sections: 4, present: 4, adhered: 4))
    #expect(report.spread(of: .templateAdherence)?.mean == 1)
    #expect(report.spread(of: .sectionsPresent)?.mean == 1)
  }

  @Test func aNoteWithoutTheSectionsScoresZeroAdherenceAndAsksTheJudgeNothing() async throws {
    let root = try VariantFixture.root(
      dev: ["memo-a": VariantFixture.gold()], variants: ["memo-a-one-on-one": oneOnOne()])
    let engine = TemplateEngine(breaking: { _ in .dropsSections })
    let judge = KnownJudge()

    let report = try await Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current
    ).run(engine, judge: judge)

    let score = try #require(report.runs[0].results[0].scored?.score)
    #expect(score.adherence == AdherenceCounts(sections: 4, present: 0, adhered: 0))
    #expect(await judge.adherenceChecks.isEmpty)
  }

  @Test func withoutAJudgeOrAVariantThereIsNoAdherenceToScore() async throws {
    let root = try VariantFixture.root(
      dev: ["memo-a": VariantFixture.gold()], variants: ["memo-a-one-on-one": oneOnOne()])
    let engine = TemplateEngine()

    let unjudged = try await Evaluation(
      fixtures: root.appending(path: "templates"), configuration: .current
    ).run(engine)
    let plain = try await Evaluation(
      fixtures: root.appending(path: "dev"), configuration: .current
    ).run(engine, judge: KnownJudge())

    #expect(unjudged.runs[0].scores[0].adherence == nil)
    #expect(plain.runs[0].scores[0].adherence == nil)
    #expect(unjudged.spread(of: .templateAdherence) == nil)
  }

  @Test func aBuiltInTemplateIsAppliedToEveryFixtureInItsOwnLanguage() async throws {
    let root = try EvalFixture.root(
      dev: ["memo-a": VariantFixture.gold(), "memo-vi-a": VariantFixture.gold(.vietnamese)],
      golden: [:])
    let engine = TemplateEngine()

    _ = try await Evaluation(
      fixtures: root.appending(path: "dev"), configuration: .current, builtInTemplate: .lecture
    ).run(engine)
    let plain = TemplateEngine()
    _ = try await Evaluation(fixtures: root.appending(path: "dev"), configuration: .current).run(
      plain)

    let lecture = [TemplateLanguage.english, .vietnamese].compactMap {
      Template.builtIn(.lecture, in: $0)
    }
    #expect(await engine.templates == lecture)
    #expect(await plain.templates.isEmpty, "Default makes no summary pass")
  }

  @Test func aTemplateThatDoesNotExistStopsTheRunInsteadOfFallingBackToDefault() async throws {
    let root = try EvalFixture.root(dev: ["memo-a": VariantFixture.gold()], golden: [:])
    let evaluation = Evaluation(
      fixtures: root.appending(path: "dev"), configuration: .current,
      builtInTemplate: TemplateID("weekly-review"))

    await #expect(throws: UnknownTemplate.self) { try await evaluation.run(TemplateEngine()) }
  }
}

@Suite struct FixedRuleTests {
  /// `draft` scored as made under a Template, with `extracted` as the Note
  /// extraction wrote in the same run (by default `draft` without sections).
  private func scored(
    _ draft: NoteDraft, extracted: NoteDraft?? = nil, gold: GoldNote = VariantFixture.gold()
  ) throws -> FixtureResult.Scored {
    let result = EngineResult(draft: draft, usage: ScriptedEngine.usage)
    let judgement = Judgement.keywords(gold: gold, made: draft, reference: draft)
    return try #require(
      Evaluation.result(
        name: "memo-a", gold: gold, durationMilliseconds: 1_000, made: result,
        extracted: extracted ?? draft.with(sections: []), reference: result,
        judgement: judgement, elapsed: .seconds(1), configuration: .current
      ).scored)
  }

  private func note(
    items: [DraftItem]? = nil, title: String = "t",
    transcript: String = "I will Send Lan the deck. Book the room. Send Lan the deck today."
  ) -> NoteDraft {
    let item = EvalFixture.draft(commitment: "Send Lan the deck.").items[0]
    return NoteDraft(
      title: title, oneLiner: "o", mode: .memo, items: items ?? [item],
      segments: [
        Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 1000, text: transcript)
      ])
  }

  @Test func aNoteThatKeepsItsCommitmentsAndSaysNothingOutOfBoundsBreaksNothing() throws {
    #expect(try FixedRuleViolations(scored(note())).broken == [])
  }

  @Test func aNoteThatDropsAnItemExtractionWroteBreaksItemsKept() throws {
    #expect(
      try FixedRuleViolations(scored(note(items: []), extracted: note())).broken == [.itemsKept])
  }

  @Test func aNoteWithAnItemExtractionDidNotWriteBreaksNoItemAdded() throws {
    let booking = EvalFixture.draft(commitment: "Book the room.").items[0]
    let made = note(items: note().items + [booking])

    #expect(try FixedRuleViolations(scored(made, extracted: note())).broken == [.noItemAdded])
  }

  @Test func aChangedItemBreaksBothItemRules() throws {
    let changed = EvalFixture.draft(commitment: "Send Lan the deck today.").items[0]

    #expect(
      try FixedRuleViolations(scored(note(items: [changed]), extracted: note())).broken
        == [.itemsKept, .noItemAdded])
  }

  /// A forbidden Item extraction wrote without the Template is extraction's
  /// quality (#92), scored on dev, and no fault of the Template.
  @Test func aForbiddenItemExtractionWroteIsNotTheTemplates() throws {
    var gold = VariantFixture.gold()
    gold.forbidden = [
      ForbiddenItem(
        kind: .commitment, text: "Book the room.", mustMention: ["room"], reason: .someoneElses)
    ]
    let booking = EvalFixture.draft(commitment: "Book the room.").items[0]
    let made = note(items: note().items + [booking])

    #expect(try FixedRuleViolations(scored(made, gold: gold)).broken == [])
  }

  /// A cassette keeps only the Note as made, so a replay cannot show the
  /// Items kept.
  @Test func aReplayWithoutExtractionsNoteKeepsNeitherItemRule() throws {
    #expect(
      try FixedRuleViolations(scored(note(), extracted: .some(nil))).broken
        == [.itemsKept, .noItemAdded])
  }

  @Test func aNoteInTheOtherLanguageBreaksNoteLanguage() throws {
    let plain = note()
    let vietnamese = NoteDraft(
      title: "Tôi sẽ gửi bản thuyết trình cho Lan", oneLiner: "Tôi sẽ gửi cho Lan vào thứ Sáu.",
      mode: plain.mode, items: plain.items, segments: plain.segments)

    #expect(try FixedRuleViolations(scored(vietnamese)).broken.contains(.noteLanguage))
  }

  @Test func theSectionsCountWhenTheLanguageOfTheNoteIsRecognised() throws {
    let plain = note()
    let sections = [
      NoteSection(
        heading: "Tóm tắt",
        text:
          "- Tôi sẽ gửi cho Lan bản thuyết trình vào thứ Sáu tuần này.\n- Cả nhóm sẽ họp lại để xem ngân sách vào tuần sau."
      )
    ]
    let draft = NoteDraft(
      title: plain.title, oneLiner: plain.oneLiner, mode: plain.mode, items: plain.items,
      segments: plain.segments, sections: sections)

    #expect(try FixedRuleViolations(scored(draft)).broken.contains(.noteLanguage))
    #expect(try !FixedRuleViolations(scored(plain)).broken.contains(.noteLanguage))
  }

  @Test func aQuoteThatIsNotInTheTranscriptBreaksQuotesVerbatim() throws {
    #expect(
      try FixedRuleViolations(scored(note(transcript: "Something else was said."))).broken
        == [.quotesVerbatim])
  }

  @Test func aTitleOverTheLimitBreaksSchemaAndLimits() throws {
    #expect(
      try FixedRuleViolations(scored(note(title: String(repeating: "t", count: 61)))).broken
        == [.schemaAndLimits])
  }
}
