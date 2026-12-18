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
    _ draft: NoteDraft = sectioned, rewrites: [ScriptedEngine.Script] = []
  ) -> ScriptedEngine {
    ScriptedEngine(
      .result(
        EngineResult(
          draft: draft,
          usage: Usage(
            audioSeconds: 1,
            tokensByModel: ["model": TokenUsage(input: 10, cachedInput: 0, output: 5)]))),
      rewrites: rewrites)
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

  @Test @MainActor func aRuleOnTheNotesWordsPicksTheTemplateWithoutWritingTheNoteAgain()
    async throws
  {
    rules.current = [Rule(when: .word("deck"), useTemplate: .brainstorm)]
    let engine = engine()
    let noteID = try await record(through: pipeline(engine: engine))

    // No Engine writes with a Template yet (#102): one run, no re-write.
    #expect(await engine.inputs.map(\.template.id) == [.default])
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

  /// No Engine writes with a Template yet (#102): choosing one for a ready
  /// Note keeps its snapshot and costs no Engine call.
  @Test @MainActor func aReWriteWithATemplateKeepsTheNoteAndCallsNoEngine() async throws {
    let watch = FakeWatch()
    let notion = ScriptedDestination("notion")
    let engine = engine()
    let pipeline = pipeline(engine: engine, destinations: [notion], watch: watch)
    let noteID = try await record(through: pipeline)
    let before = try storedNote(noteID)
    let (title, oneLiner, sections, usage) = (
      before.title, before.oneLiner, before.sections, before.usage
    )
    let items = before.orderedItems.map(\.text)

    try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))

    #expect(await engine.inputs.count == 1, "no second transcription")
    #expect(await engine.extractions.isEmpty, "no Engine call")
    let note = try storedNote(noteID)
    #expect(note.title == title)
    #expect(note.oneLiner == oneLiner)
    #expect(note.sections == sections)
    #expect(note.orderedItems.map(\.text) == items)
    #expect(note.usage == usage)
    #expect(note.appliedTemplate?.id == .brainstorm)
    #expect(note.appliedTemplate?.source == .note)
    #expect(notion.deliveries.count == 1, "a re-write sends nothing to a Destination")
  }

  @Test @MainActor func aOneOffInstructionIsKeptOnTheNote() async throws {
    let engine = engine()
    let pipeline = pipeline(engine: engine)
    let noteID = try await record(through: pipeline)

    try await pipeline.rewrite(noteID: noteID, with: .oneOff("  Drop the action items.  "))

    #expect(await engine.extractions.isEmpty)
    let applied = try #require(try storedNote(noteID).appliedTemplate)
    #expect(applied.id == nil)
    #expect(applied.source == .oneOff)
    #expect(applied.instructions == "Drop the action items.")
    await #expect(throws: RewriteError.emptyInstructions) {
      try await pipeline.rewrite(noteID: noteID, with: .oneOff("   "))
    }
  }

  // MARK: - Preview

  @Test @MainActor func aPreviewShowsTheNoteAsItIsAndCallsNoEngine() async throws {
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

    #expect(preview == NotePreview(title: title, oneLiner: oneLiner, sections: sections))
    #expect(await engine.extractions.isEmpty, "no Engine call")
    let note = try storedNote(noteID)
    #expect(note.usage == usage, "nothing is spent")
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
