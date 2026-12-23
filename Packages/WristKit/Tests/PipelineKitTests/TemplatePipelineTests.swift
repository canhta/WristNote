import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// Templates at the pipeline seam (ADR-0012): which Template the summary
/// pass is given by precedence, what the stored Note keeps of it, that no
/// Template ever changes an Item, and re-writing a ready Note's sections from
/// its stored transcript.
@Suite struct TemplatePipelineTests {
  let container: ModelContainer
  let directory: URL
  let rules = Changeable<[Rule]>([])
  let settings = Changeable(TemplateSettings())
  let profile = Changeable(Profile())
  let startedAt = Date(timeIntervalSince1970: 1_800_000_000)

  /// What extraction writes: Items, never sections.
  static let extracted = NoteDraft(
    title: "Stand-up", oneLiner: "The team checked in.", mode: .meeting,
    items: [
      Fixture.item(.commitment, "I will send the deck.", segments: [0]),
      Fixture.item(.keyPoint, "The release is on track.", owner: .others, segments: [1]),
    ],
    segments: [Fixture.segment(0, "I will send the deck."), Fixture.segment(1, "On track.")])

  static let extractionUsage = Usage(
    audioSeconds: 1, tokensByModel: ["model": TokenUsage(input: 10, cachedInput: 0, output: 5)])

  /// What the fake summary pass writes for `template`.
  static func written(_ template: Template?) -> [NoteSection] {
    (template?.sections ?? []).map {
      NoteSection(heading: $0.heading, text: "- About \($0.heading).")
    }
  }

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(
    engine: ScriptedEngine,
    destinations: [any Destination] = [],
    calendar: (any CalendarSource)? = nil,
    watch: FakeWatch? = nil
  ) -> NotePipeline {
    let rules = rules
    let settings = settings
    let profile = profile
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: destinations,
      profile: { profile.current },
      rules: { rules.current },
      templates: { settings.current },
      interfaceLanguage: { .english },
      calendar: { calendar },
      watch: watch
    )
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note {
    try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
  }

  @discardableResult
  func record(
    through pipeline: NotePipeline, mode: Mode = .meeting, at offset: TimeInterval = 0
  ) async throws -> UUID {
    let chunks = try Fixture.chunks(
      count: 1, mode: mode, startedAt: startedAt.addingTimeInterval(offset))
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  func engine(
    _ draft: NoteDraft = extracted, sections: [ScriptedEngine.SectionsScript] = []
  ) -> ScriptedEngine {
    ScriptedEngine(
      .result(EngineResult(draft: draft, usage: Self.extractionUsage)), sections: sections)
  }

  // MARK: - Precedence

  @Test @MainActor func withNothingSetTheNoteIsWrittenWithDefaultAndNoSummaryPass() async throws {
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(await engine.inputs.count == 1)
    #expect(await engine.sectionInputs.isEmpty, "Default makes no extra call")
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.source == .default)
    #expect(note.appliedTemplate?.id == .default)
    #expect(note.sections.isEmpty)
    #expect(note.usage == Self.extractionUsage)
  }

  @Test @MainActor func theModeDefaultIsUsedForAChosenMode() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine), mode: .meeting)

    let template = try #require(await engine.sectionInputs.first?.template)
    #expect(template == Template.builtIn(.oneOnOne, in: .english))
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.source == .mode)
    #expect(note.appliedTemplate?.instructions == template.instructions)
    #expect(note.sections == Self.written(template))
    #expect(note.usage == Self.extractionUsage.adding(ScriptedEngine.sectionsUsage))
  }

  @Test @MainActor func aRuleOnTheEventTitleBeatsTheModeDefault() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])
    rules.current = [
      Rule(when: .eventWord("stand-up"), sendTo: .reminders),
      Rule(when: .eventWord("stand-up"), useTemplate: .standUp),
    ]
    let calendar = FakeCalendar([.make("Daily stand-up", from: startedAt)])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine, calendar: calendar))

    #expect(await engine.sectionInputs.first?.template.id == .standUp)
    #expect(try storedNote(noteID).appliedTemplate?.source == .rule)
  }

  @Test @MainActor func theSeriesDefaultBeatsARule() async throws {
    rules.current = [Rule(when: .eventWord("sync"), useTemplate: .standUp)]
    let calendar = FakeCalendar([.make("Design sync", from: startedAt, seriesID: "design")])
    let engine = engine()
    let pipeline = pipeline(engine: engine, calendar: calendar)
    try await record(through: pipeline)
    let series = try #require(try container.mainContext.fetch(FetchDescriptor<Series>()).first)
    series.defaultTemplate = .brainstorm
    try container.mainContext.save()

    let second = try await record(through: pipeline, at: 60)

    #expect(await engine.sectionInputs.map(\.template.id) == [.standUp, .brainstorm])
    #expect(try storedNote(second).appliedTemplate?.source == .series)
  }

  @Test @MainActor func aTemplateChosenForTheEventBeatsTheSeries() async throws {
    let calendar = FakeCalendar([.make("Design sync", from: startedAt, seriesID: "design")])
    let engine = engine()
    let pipeline = pipeline(engine: engine, calendar: calendar)
    try await record(through: pipeline)
    let series = try #require(try container.mainContext.fetch(FetchDescriptor<Series>()).first)
    series.defaultTemplate = .brainstorm
    try container.mainContext.save()
    settings.current.choose(
      .interview, forEventTitled: "Design sync", startingAt: startedAt, now: startedAt)

    let second = try await record(through: pipeline, at: 60)

    #expect(await engine.sectionInputs.last?.template.id == .interview)
    #expect(try storedNote(second).appliedTemplate?.source == .note)
  }

  @Test @MainActor func aRuleOnTheNotesWordsPicksTheTemplateOfTheSummaryPass() async throws {
    rules.current = [Rule(when: .word("deck"), useTemplate: .brainstorm)]
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    // The words are known once the Note is extracted, and it is extracted once.
    #expect(await engine.inputs.count == 1)
    #expect(await engine.extractions.isEmpty)
    #expect(await engine.sectionInputs.map(\.template.id) == [.brainstorm])
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.id == .brainstorm)
    #expect(note.appliedTemplate?.source == .rule)
    #expect(note.sections == Self.written(Template.builtIn(.brainstorm, in: .english)))
  }

  @Test @MainActor func anAutoRecordingGetsTheDefaultOfTheModeItTurnsOutToBe() async throws {
    settings.current = TemplateSettings(modeDefaults: [.memo: .standUp])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine), mode: .auto)

    // A short auto Recording is a memo before the Engine runs.
    #expect(await engine.sectionInputs.first?.template.id == .standUp)
    #expect(await engine.sectionInputs.first?.mode == .memo)
    #expect(try storedNote(noteID).appliedTemplate?.source == .mode)
  }

  @Test @MainActor func builtInsAreSentInTheWearersNoteLanguage() async throws {
    profile.current = Profile(noteLanguage: .vietnamese)
    settings.current = TemplateSettings(modeDefaults: [.meeting: .standUp])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(await engine.sectionInputs.first?.template.name == "Họp nhanh")
    #expect(await engine.sectionInputs.first?.noteLanguage == .vietnamese)
    #expect(try storedNote(noteID).appliedTemplate?.name == "Họp nhanh")
  }

  // MARK: - Items

  /// The contract of #102: whatever Template is resolved, the Note's Items,
  /// title and one-liner are exactly what extraction wrote with Default,
  /// and extraction is asked the same thing.
  @Test(arguments: Template.builtIns(in: .english).filter { !$0.isDefault }.map(\.id))
  @MainActor func aTemplateNeverChangesAnItem(_ id: TemplateID) async throws {
    let engine = engine()
    let pipeline = pipeline(engine: engine)
    let plain = try await record(through: pipeline)
    settings.current = TemplateSettings(modeDefaults: [.meeting: id])
    let templated = try await record(through: pipeline, at: 60)

    let (before, after) = (try storedNote(plain), try storedNote(templated))
    #expect(after.appliedTemplate?.id == id)
    #expect(!after.sections.isEmpty)
    #expect(after.orderedItems.map(\.content) == before.orderedItems.map(\.content))
    #expect(after.title == before.title)
    #expect(after.oneLiner == before.oneLiner)
    #expect(after.flaggedMarks == before.flaggedMarks)
    let inputs = await engine.inputs
    #expect(inputs.count == 2)
    #expect(inputs[0].mode == inputs[1].mode && inputs[0].noteLanguage == inputs[1].noteLanguage)
    let passed = try #require(await engine.sectionInputs.first)
    #expect(passed.items.map(\.text) == before.orderedItems.map(\.text))
    #expect(passed.title == before.title)
  }

  @Test @MainActor func onlyTheSectionsWithAHeadingAndTextAreStored() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .standUp])
    let engine = engine(sections: [
      .result(
        SectionsResult(
          sections: [
            NoteSection(heading: " Done ", text: "- The deck is revised. "),
            NoteSection(heading: "  ", text: "- No heading."),
            NoteSection(heading: "Blockers", text: "   "),
          ], usage: .none))
    ])
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(
      try storedNote(noteID).sections == [
        NoteSection(heading: "Done", text: "- The deck is revised.")
      ])
  }

  /// The Items are written and paid for by then: a Note without its sections
  /// says so and offers Write Again, rather than being made again from its
  /// audio.
  @Test @MainActor func aFailedSummaryPassLeavesANoteThatSaysItLacksSections() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .standUp])
    let watch = FakeWatch()
    let engine = engine(sections: [.failure])
    let noteID = try await record(through: pipeline(engine: engine, watch: watch))

    let note = try storedNote(noteID)
    #expect(note.status == .ready)
    #expect(note.orderedItems.count == 2)
    #expect(note.lacksSections)
    #expect(note.problem == .other)
    #expect(note.usage == Self.extractionUsage)
    #expect(watch.notes.count == 1)
  }

  // MARK: - Snapshot

  @Test @MainActor func editingOrDeletingATemplateNeverChangesTheNote() async throws {
    let client = Template(
      name: "Client", instructions: "Focus on the budget.",
      sections: [TemplateSection(heading: "Budget")])
    settings.current = TemplateSettings(custom: [client], modeDefaults: [.meeting: client.id])
    let noteID = try await record(through: pipeline(engine: engine()))

    var edited = client
    edited.instructions = "Focus on the timeline."
    settings.current.save(edited)
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.instructions == "Focus on the budget.")
    #expect(note.appliedTemplate?.isOutdated(comparedWith: edited) == true)

    settings.current.delete(client.id)
    #expect(try storedNote(noteID).appliedTemplate?.instructions == "Focus on the budget.")
    #expect(
      try storedNote(noteID).appliedTemplate?.sections == [TemplateSection(heading: "Budget")])
  }

  // MARK: - Re-writing

  /// A re-write runs only the summary pass, on the stored transcript and
  /// Items: nothing is transcribed or extracted again, and no Item changes.
  @Test @MainActor func aReWriteWritesOnlyTheSectionsAndKeepsEveryItem() async throws {
    let watch = FakeWatch()
    let notion = ScriptedDestination("notion")
    let engine = engine()
    let pipeline = pipeline(engine: engine, destinations: [notion], watch: watch)
    let noteID = try await record(through: pipeline)
    let before = try storedNote(noteID)
    let (title, oneLiner, usage, segments) = (
      before.title, before.oneLiner, before.usage, before.segments
    )
    let items = before.orderedItems.map(\.content)

    try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))

    #expect(await engine.inputs.count == 1, "no second transcription")
    #expect(await engine.extractions.isEmpty, "no second extraction")
    let passed = try #require(await engine.sectionInputs.first)
    #expect(passed.noteID == noteID)
    #expect(passed.segments == segments)
    #expect(passed.items.map(\.text) == items.map(\.text))
    #expect(passed.mode == .meeting)
    let note = try storedNote(noteID)
    #expect(note.title == title)
    #expect(note.oneLiner == oneLiner)
    #expect(note.orderedItems.map(\.content) == items)
    #expect(note.sections == Self.written(Template.builtIn(.brainstorm, in: .english)))
    #expect(note.usage == usage.adding(ScriptedEngine.sectionsUsage))
    #expect(note.appliedTemplate?.id == .brainstorm)
    #expect(note.appliedTemplate?.source == .note)
    #expect(notion.deliveries.count == 1, "a re-write sends nothing to a Destination")
    #expect(watch.notes.count == 2, "the Watch gets the re-written Note")
  }

  @Test @MainActor func aReWriteWithDefaultDropsTheSectionsWithoutACall() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .standUp])
    let engine = engine()
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)
    let usage = try storedNote(noteID).usage

    try await pipeline.rewrite(noteID: noteID, with: .template(.default))

    #expect(await engine.sectionInputs.count == 1, "only the first Note's pass")
    let note = try storedNote(noteID)
    #expect(note.sections.isEmpty)
    #expect(note.usage == usage)
    #expect(note.appliedTemplate?.id == .default)
  }

  @Test @MainActor func aFailedReWriteLeavesTheNoteAsItWas() async throws {
    let engine = engine(sections: [.failure])
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)
    let before = try storedNote(noteID)
    let (sections, usage, applied) = (before.sections, before.usage, before.appliedTemplate)

    await #expect(throws: ScriptedEngine.Failure.self) {
      try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))
    }

    let note = try storedNote(noteID)
    #expect(note.sections == sections)
    #expect(note.usage == usage)
    #expect(note.appliedTemplate == applied)
  }

  /// An empty result is no success: it replaced a Note's sections with
  /// nothing and said "Written with Client check-in". Its cost is kept.
  @Test @MainActor func aReWriteThatWritesNothingFailsAndKeepsTheSections() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .standUp])
    let nothing = SectionsResult(
      sections: [NoteSection(heading: "Ideas", text: " ")], usage: ScriptedEngine.sectionsUsage)
    let written = SectionsResult(
      sections: [NoteSection(heading: "Done", text: "- The deck.")], usage: .none)
    let engine = engine(sections: [.result(written), .result(nothing), .result(nothing)])
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)
    let brainstorm = try #require(Template.builtIn(.brainstorm, in: .english))

    await #expect(throws: RewriteError.nothingWritten) {
      try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))
    }
    await #expect(throws: RewriteError.nothingWritten) {
      try await pipeline.preview(noteID: noteID, template: brainstorm)
    }

    let note = try storedNote(noteID)
    #expect(note.sections == written.sections)
    #expect(note.appliedTemplate?.id == .standUp)
    let spent = ScriptedEngine.sectionsUsage
    #expect(note.usage == Self.extractionUsage.adding(spent).adding(spent))
  }

  @Test @MainActor func aOneOffInstructionShapesTheSectionsAndNeverTheItems() async throws {
    let engine = engine()
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)
    let items = try storedNote(noteID).orderedItems.map(\.content)

    try await pipeline.rewrite(noteID: noteID, with: .oneOff("  Drop the action items.  "))

    #expect(await engine.sectionInputs.last?.template.instructions == "Drop the action items.")
    let note = try storedNote(noteID)
    #expect(note.orderedItems.map(\.content) == items)
    let applied = try #require(note.appliedTemplate)
    #expect(applied.id == nil)
    #expect(applied.source == .oneOff)
    #expect(applied.instructions == "Drop the action items.")
    await #expect(throws: RewriteError.emptyInstructions) {
      try await pipeline.rewrite(noteID: noteID, with: .oneOff("   "))
    }
  }

  @Test @MainActor func aReWriteWithoutAnEngineLeavesTheNote() async throws {
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))
    let without = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: needsKey,
      destinations: [])

    await #expect(throws: RewriteError.blocked(.engine(.openAIKeyNeeded))) {
      try await without.rewrite(noteID: noteID, with: .template(.brainstorm))
    }
    #expect(try storedNote(noteID).appliedTemplate?.id == .default)
  }

  // MARK: - Preview

  @Test @MainActor func aPreviewWritesTheSectionsWithoutChangingTheNote() async throws {
    let watch = FakeWatch()
    let engine = engine()
    let pipeline = pipeline(engine: engine, watch: watch)
    let noteID = try await record(through: pipeline)
    let before = try storedNote(noteID)
    let (title, oneLiner, sections, usage) = (
      before.title, before.oneLiner, before.sections, before.usage
    )
    let applied = before.appliedTemplate
    let draft = Template(
      name: "Unsaved", instructions: "Focus on ideas.",
      sections: [TemplateSection(heading: "Ideas")])

    let preview = try await pipeline.preview(noteID: noteID, template: draft)

    #expect(
      preview == NotePreview(title: title, oneLiner: oneLiner, sections: Self.written(draft)))
    #expect(await engine.sectionInputs.last?.template == draft.limited())
    let note = try storedNote(noteID)
    #expect(note.sections == sections)
    #expect(note.usage == usage.adding(ScriptedEngine.sectionsUsage), "the call is paid for")
    #expect(note.appliedTemplate == applied)
    #expect(watch.notes.count == 1, "the Watch is not told")
    await #expect(throws: RewriteError.noteNotReady) {
      try await pipeline.preview(noteID: UUID(), template: draft)
    }
  }

  @Test @MainActor func onlyAReadyNoteWithAKnownTemplateIsReWritten() async throws {
    let pipeline = pipeline(engine: engine())
    await #expect(throws: RewriteError.noteNotReady) {
      try await pipeline.rewrite(noteID: UUID(), with: .template(.brainstorm))
    }
    let noteID = try await record(through: pipeline)
    await #expect(throws: RewriteError.templateNotFound) {
      try await pipeline.rewrite(noteID: noteID, with: .template(.custom()))
    }
  }

  @Test @MainActor func aTemplatesTextIsNeverLogged() async throws {
    let start = Date.now
    let client = Template(
      name: "QUOKKALANTERN", instructions: "Focus on TAPIRCOMPASS numbers.",
      sections: [TemplateSection(heading: "WOMBATHARBOR", focus: "MARMOTVIOLET")])
    settings.current = TemplateSettings(custom: [client], modeDefaults: [.meeting: client.id])
    let pipeline = pipeline(engine: engine())
    let noteID = try await record(through: pipeline)
    try await pipeline.rewrite(noteID: noteID, with: .oneOff("Only SALAMANDERQUILT."))
    _ = try await pipeline.preview(noteID: noteID, template: client)

    let logged = try LogPrivacyTests.messages(since: start).joined(separator: "\n")
    #expect(logged.contains(noteID.uuidString))
    for secret in [
      "QUOKKALANTERN", "TAPIRCOMPASS", "WOMBATHARBOR", "MARMOTVIOLET", "SALAMANDERQUILT",
    ] {
      #expect(!logged.contains(secret))
    }
  }
}
