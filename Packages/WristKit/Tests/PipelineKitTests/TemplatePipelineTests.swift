import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// Templates at the pipeline seam (ADR-0012): which Template the Engine is
/// given by precedence, what the stored Note keeps of it, and re-writing a
/// ready Note from its stored transcript.
@Suite struct TemplatePipelineTests {
  let container: ModelContainer
  let directory: URL
  let rules = Changeable<[Rule]>([])
  let settings = Changeable(TemplateSettings())
  let profile = Changeable(Profile())
  let startedAt = Date(timeIntervalSince1970: 1_800_000_000)

  static let sectioned = NoteDraft(
    title: "Stand-up", oneLiner: "The team checked in.", mode: .meeting,
    items: [
      Fixture.item(.commitment, "I will send the deck.", segments: [0]),
      Fixture.item(.keyPoint, "The release is on track.", owner: .others, segments: [1]),
    ],
    segments: [Fixture.segment(0, "I will send the deck."), Fixture.segment(1, "On track.")],
    sections: [
      NoteSection(heading: "Done", text: "- The deck is revised."),
      NoteSection(heading: "  ", text: "- No heading."),
      NoteSection(heading: "Blockers", text: "   "),
    ])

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
    _ draft: NoteDraft = sectioned, rewrites: [ScriptedEngine.Script] = [],
    takesTemplate: Bool = true
  ) -> ScriptedEngine {
    ScriptedEngine(
      .result(
        EngineResult(
          draft: draft,
          usage: Usage(
            audioSeconds: 1,
            tokensByModel: ["model": TokenUsage(input: 10, cachedInput: 0, output: 5)]))),
      rewrites: rewrites, takesTemplate: takesTemplate)
  }

  // MARK: - Precedence

  @Test @MainActor func withNothingSetTheNoteIsWrittenWithDefault() async throws {
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(await engine.inputs.first?.template.id == .default)
    #expect(await engine.extractions.isEmpty)
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.source == .default)
    #expect(note.appliedTemplate?.id == .default)
  }

  @Test @MainActor func theModeDefaultIsUsedForAChosenMode() async throws {
    settings.current = TemplateSettings(modeDefaults: [.meeting: .oneOnOne])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine), mode: .meeting)

    let template = try #require(await engine.inputs.first?.template)
    #expect(template == Template.builtIn(.oneOnOne, in: .english))
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.source == .mode)
    #expect(note.appliedTemplate?.instructions == template.instructions)
    #expect(note.sections == [NoteSection(heading: "Done", text: "- The deck is revised.")])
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

    #expect(await engine.inputs.first?.template.id == .standUp)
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

    #expect(await engine.inputs.map(\.template.id) == [.standUp, .brainstorm])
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

    #expect(await engine.inputs.last?.template.id == .interview)
    #expect(try storedNote(second).appliedTemplate?.source == .note)
  }

  @Test @MainActor func aRuleOnTheNotesWordsWritesItAgainOnceTheWordsAreKnown() async throws {
    rules.current = [Rule(when: .word("deck"), useTemplate: .brainstorm)]
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(await engine.inputs.map(\.template.id) == [.default])
    let extractions = await engine.extractions
    #expect(extractions.map(\.input.template.id) == [.brainstorm])
    #expect(extractions.first?.transcript == Self.sectioned.segments)
    let note = try storedNote(noteID)
    #expect(note.appliedTemplate?.id == .brainstorm)
    #expect(note.appliedTemplate?.source == .rule)
    // Both Engine runs are counted.
    #expect(note.usage.tokensByModel["model"] == TokenUsage(input: 20, cachedInput: 0, output: 10))
  }

  @Test @MainActor func anEngineWhosePromptTakesNoTemplateIsNotPaidToWriteItAgain()
    async throws
  {
    rules.current = [Rule(when: .word("deck"), useTemplate: .brainstorm)]
    let engine = engine(takesTemplate: false)
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(await engine.inputs.count == 1)
    #expect(await engine.extractions.isEmpty)
    let note = try storedNote(noteID)
    // The Note keeps the Template precedence picked, and only one run is paid for.
    #expect(note.appliedTemplate?.id == .brainstorm)
    #expect(note.appliedTemplate?.source == .rule)
    #expect(note.usage.tokensByModel["model"] == TokenUsage(input: 10, cachedInput: 0, output: 5))
  }

  @Test @MainActor func anAutoRecordingGetsTheDefaultOfTheModeItTurnsOutToBe() async throws {
    settings.current = TemplateSettings(modeDefaults: [.memo: .standUp])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine), mode: .auto)

    // A short auto Recording is a memo before the Engine runs.
    #expect(await engine.inputs.first?.template.id == .standUp)
    #expect(await engine.extractions.isEmpty)
    #expect(try storedNote(noteID).appliedTemplate?.source == .mode)
  }

  @Test @MainActor func builtInsAreSentInTheWearersNoteLanguage() async throws {
    profile.current = Profile(noteLanguage: .vietnamese)
    settings.current = TemplateSettings(modeDefaults: [.meeting: .standUp])
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    #expect(await engine.inputs.first?.template.name == "Họp nhanh")
    #expect(try storedNote(noteID).appliedTemplate?.name == "Họp nhanh")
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

  static let rewritten = NoteDraft(
    title: "Deck review", oneLiner: "Ideas for the deck.", mode: .memo,
    items: [
      Fixture.item(.commitment, "I'll send the revised deck today.", segments: [0]),
      Fixture.item(.decision, "We keep the release date.", owner: .others, segments: [1]),
    ],
    segments: [], sections: [NoteSection(heading: "Ideas", text: "- A shorter deck.")])

  @Test @MainActor func reWritingUsesTheStoredTranscriptAndReplacesTheSummary() async throws {
    let watch = FakeWatch()
    let notion = ScriptedDestination("notion")
    let engine = engine(rewrites: [.result(EngineResult(draft: Self.rewritten, usage: .none))])
    let pipeline = pipeline(engine: engine, destinations: [notion], watch: watch)
    let noteID = try await record(through: pipeline)
    let transcript = try storedNote(noteID).segments

    try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))

    #expect(await engine.inputs.count == 1, "no second transcription")
    let extraction = try #require(await engine.extractions.first)
    #expect(extraction.transcript == transcript)
    #expect(extraction.input.segments.isEmpty)
    #expect(extraction.input.template.id == .brainstorm)
    let note = try storedNote(noteID)
    #expect(note.title == "Deck review")
    #expect(note.oneLiner == "Ideas for the deck.")
    #expect(note.sections == [NoteSection(heading: "Ideas", text: "- A shorter deck.")])
    #expect(note.segments == transcript)
    #expect(note.appliedTemplate?.id == .brainstorm)
    #expect(note.appliedTemplate?.source == .note)
    #expect(watch.notes.map(\.title) == ["Stand-up", "Deck review"])
    #expect(notion.deliveries.count == 1, "a re-write sends nothing to a Destination")
  }

  @Test @MainActor func itemsAlreadySentAreKeptAsTheyAreAndNeverSentAgain() async throws {
    let reminders = ScriptedDestination("reminders", itemKinds: [.commitment])
    let engine = engine(rewrites: [.result(EngineResult(draft: Self.rewritten, usage: .none))])
    let pipeline = pipeline(engine: engine, destinations: [reminders])
    let noteID = try await record(through: pipeline)
    let sent = try storedNote(noteID).orderedItems.filter { $0.kind == .commitment }
    #expect(sent.map(\.deliveredTo) == [[.reminders]])
    #expect(try storedNote(noteID).orderedItems.first { $0.kind == .keyPoint }?.deliveredTo == [])

    try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))

    let items = try storedNote(noteID).orderedItems
    #expect(items.map(\.text) == ["I will send the deck.", "We keep the release date."])
    #expect(items.map(\.position) == [0, 1])
    #expect(items[0].deliveredTo == [.reminders])
    #expect(reminders.deliveries.count == 1)
    #expect(reminders.deliveries.first?.items.map(\.text) == ["I will send the deck."])
    #expect(try container.mainContext.fetch(FetchDescriptor<Item>()).count == 2)
  }

  @Test @MainActor func aOneOffInstructionGoesThroughTheSameContractAndIsKeptOnTheNote()
    async throws
  {
    let engine = engine(rewrites: [.result(EngineResult(draft: Self.rewritten, usage: .none))])
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)

    try await pipeline.rewrite(noteID: noteID, with: .oneOff("  Drop the action items.  "))

    let template = try #require(await engine.extractions.first?.input.template)
    #expect(template.instructions == "Drop the action items.")
    let applied = try #require(try storedNote(noteID).appliedTemplate)
    #expect(applied.id == nil)
    #expect(applied.source == .oneOff)
    #expect(applied.instructions == "Drop the action items.")
    await #expect(throws: RewriteError.templateNotFound) {
      try await pipeline.rewrite(noteID: noteID, with: .oneOff("   "))
    }
  }

  // MARK: - Preview

  @Test @MainActor func aPreviewShowsTheTemplateOnTheStoredTranscriptAndChangesNothing()
    async throws
  {
    let watch = FakeWatch()
    let notion = ScriptedDestination("notion")
    let used = Usage(
      audioSeconds: 0, tokensByModel: ["model": TokenUsage(input: 7, cachedInput: 0, output: 3)])
    let engine = engine(rewrites: [.result(EngineResult(draft: Self.rewritten, usage: used))])
    let pipeline = pipeline(engine: engine, destinations: [notion], watch: watch)
    let noteID = try await record(through: pipeline)
    let before = try storedNote(noteID)
    let (title, oneLiner, sections) = (before.title, before.oneLiner, before.sections)
    let items = before.orderedItems.map(\.text)
    let applied = before.appliedTemplate
    let usageBefore = before.usage
    let draft = Template(
      name: "Unsaved", instructions: "Focus on ideas.",
      sections: [TemplateSection(heading: "Ideas")])

    let preview = try await pipeline.preview(noteID: noteID, template: draft)

    #expect(preview.title == "Deck review")
    #expect(preview.oneLiner == "Ideas for the deck.")
    #expect(preview.sections == [NoteSection(heading: "Ideas", text: "- A shorter deck.")])
    let extraction = try #require(await engine.extractions.first)
    #expect(extraction.transcript == before.segments)
    #expect(extraction.input.template.instructions == "Focus on ideas.")
    #expect(await engine.inputs.count == 1, "no second transcription")
    let note = try storedNote(noteID)
    #expect(note.title == title)
    #expect(note.oneLiner == oneLiner)
    #expect(note.sections == sections)
    #expect(note.orderedItems.map(\.text) == items)
    #expect(note.appliedTemplate == applied)
    #expect(note.usage == usageBefore.adding(used), "the call is counted")
    #expect(watch.notes.count == 1, "the Watch is not told")
    #expect(notion.deliveries.count == 1, "no Destination is sent anything")
  }

  @Test @MainActor func aPreviewOfAOneOffInstructionAndItsFailuresLeaveTheNoteAlone()
    async throws
  {
    let engine = engine(rewrites: [
      .result(EngineResult(draft: Self.rewritten, usage: .none)), .failure,
    ])
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)
    let oneOff = Template(id: TemplateID("one-off"), name: "", instructions: "Be brief.")

    _ = try await pipeline.preview(noteID: noteID, template: oneOff)
    await #expect(throws: ScriptedEngine.Failure.self) {
      try await pipeline.preview(noteID: noteID, template: oneOff)
    }
    await #expect(throws: RewriteError.noteNotReady) {
      try await pipeline.preview(noteID: UUID(), template: oneOff)
    }
    let note = try storedNote(noteID)
    #expect(note.title == "Stand-up")
    #expect(note.appliedTemplate?.source == .default)
  }

  @Test @MainActor func aFailedReWriteLeavesTheNoteAsItWas() async throws {
    let engine = engine(rewrites: [.failure])
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)
    let before = try storedNote(noteID)
    let title = before.title
    let items = before.orderedItems.map(\.text)

    await #expect(throws: ScriptedEngine.Failure.self) {
      try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))
    }
    let after = try storedNote(noteID)
    #expect(after.title == title)
    #expect(after.orderedItems.map(\.text) == items)
    #expect(after.appliedTemplate?.source == .default)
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
    let engine = engine(rewrites: [.result(EngineResult(draft: Self.rewritten, usage: .none))])
    let pipeline = pipeline(engine: engine)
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
