import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// What the Engine is told about the Wearer: the profile, the terms learned
/// from corrections, and how both reach transcription as keywords.
@Suite struct ProfileVocabularyTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func pipeline(
    _ engine: any Engine, profile: Profile = Profile(),
    templates: TemplateSettings = TemplateSettings()
  ) -> NotePipeline {
    NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [],
      profile: { profile },
      templates: { templates }
    )
  }

  /// A meeting Note that says "Lann" in every place it shows words, written
  /// with a Template so the summary pass gives it sections, one Item already
  /// in Reminders.
  static let misheard = NoteDraft(
    title: "Deck for Lann", oneLiner: "Lann wants the deck by Friday.", mode: .meeting,
    items: [
      DraftItem(
        kind: .commitment, text: "Send Lann the deck.", title: "Send Lann the deck",
        details: "Lann needs it before the review.", wristText: "Deck to Lann", owner: .me,
        due: nil, confidence: 0.9, evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0),
        quote: "Send Lann the deck"),
      Fixture.item(.keyPoint, "Lana runs the review.", owner: .others),
    ],
    segments: [Fixture.segment(0, "Send Lann the deck by Friday, Lana runs the review.")])

  /// The sections the summary pass writes for the misheard meeting.
  static let misheardSections = [
    NoteSection(heading: "Lann", text: "- Lann owns the deck.\n- Lana reviews.")
  ]

  /// Records the misheard meeting with a Template and puts its first Item in
  /// Reminders.
  func recordMisheard() async throws -> (NotePipeline, UUID) {
    let pipeline = pipeline(
      ScriptedEngine(
        .result(
          EngineResult(draft: Self.misheard, usage: Usage(audioSeconds: 1, tokensByModel: [:]))),
        sections: [
          .result(
            SectionsResult(sections: Self.misheardSections, usage: ScriptedEngine.sectionsUsage))
        ]),
      templates: TemplateSettings(modeDefaults: [.meeting: .oneOnOne]))
    let chunks = try Fixture.chunks(count: 1, mode: .meeting)
    for chunk in chunks { try await pipeline.receive(chunk) }
    let noteID = chunks[0].metadata.recording.noteID
    try await MainActor.run {
      let note = try #require(try storedNote(noteID))
      note.orderedItems.first?.deliveredTo = [.reminders]
      try container.mainContext.save()
    }
    return (pipeline, noteID)
  }

  static func draft(_ text: String) -> NoteDraft {
    Fixture.draft(segments: [Fixture.segment(0, text)])
  }

  /// Records one Recording and returns its Note ID.
  @discardableResult
  func record(with pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 1)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  @MainActor func learnedTerms() throws -> [String] {
    try container.mainContext.fetch(
      FetchDescriptor<LearnedTerm>(sortBy: [SortDescriptor(\.learnedAt)])
    )
    .map(\.text)
  }

  @Test(arguments: NoteLanguage.allCases)
  func theWearersNoteLanguageReachesTheEngine(language: NoteLanguage) async throws {
    let engine = ScriptedEngine(draft: Self.draft("Words."))

    try await record(with: pipeline(engine, profile: Profile(noteLanguage: language)))

    #expect(try #require(await engine.inputs.first).noteLanguage == language)
  }

  @Test func theProfileNameRoleAndVocabularyReachTheEngine() async throws {
    let engine = ScriptedEngine(draft: Self.draft("Words."))
    let pipeline = pipeline(
      engine,
      profile: Profile(name: "Huy", role: "Product manager", vocabulary: ["Kubernetes", "Lan"]))

    try await record(with: pipeline)

    let input = try #require(await engine.inputs.first)
    #expect(input.wearerName == "Huy")
    #expect(input.wearerRole == "Product manager")
    #expect(input.vocabulary == ["Huy", "Kubernetes", "Lan"])
  }

  @Test @MainActor func aCorrectionAddsALearnedTermAndTheNextEngineRequestIncludesIt() async throws
  {
    let engine = ScriptedEngine(draft: Self.draft("Send the deck to Lann by Friday."))
    let pipeline = pipeline(engine, profile: Profile(vocabulary: ["Kubernetes"]))
    let noteID = try await record(with: pipeline)

    try await pipeline.correct(noteID: noteID, heard: "Lann", meant: "Lan")
    try await record(with: pipeline)

    #expect(try learnedTerms() == ["Lan"])
    let note = try #require(try storedNote(noteID))
    #expect(note.segments.first?.text == "Send the deck to Lan by Friday.")
    let inputs = await engine.inputs
    #expect(inputs.count == 2)
    #expect(inputs[0].vocabulary == ["Kubernetes"])
    #expect(inputs[1].vocabulary == ["Kubernetes", "Lan"])
  }

  @Test @MainActor func aLearnedTermStaysForEveryLaterNoteAndIsNotLearnedTwice() async throws {
    let engine = ScriptedEngine(draft: Self.draft("Ask Minhh and minhh again."))
    let pipeline = pipeline(engine)
    let noteID = try await record(with: pipeline)

    try await pipeline.correct(noteID: noteID, heard: "Minhh", meant: "Minh")
    try await pipeline.correct(noteID: noteID, heard: "minhh", meant: "minh")
    try await record(with: pipeline)
    try await record(with: pipeline)

    #expect(try learnedTerms().count == 1)
    let inputs = await engine.inputs
    #expect(inputs.suffix(2).map(\.vocabulary) == [["Minh"], ["Minh"]])
  }

  @Test @MainActor func aCorrectionReplacesWholeWordsOnlyInEverySegment() async throws {
    let engine = ScriptedEngine(
      draft: Fixture.draft(segments: [
        Fixture.segment(0, "Lan, Lana and Lan."), Fixture.segment(1, "Lan again."),
        Fixture.segment(2, "Lana only."),
      ]))
    let pipeline = pipeline(engine)
    let noteID = try await record(with: pipeline)

    try await pipeline.correct(noteID: noteID, heard: "Lan", meant: "Lân")

    let note = try #require(try storedNote(noteID))
    let texts = note.segments.sorted { $0.id < $1.id }.map(\.text)
    #expect(texts == ["Lân, Lana and Lân.", "Lân again.", "Lana only."])
    #expect(try learnedTerms() == ["Lân"])
  }

  @Test @MainActor func undoingACorrectionPutsTheTranscriptBackAndForgetsWhatItTaught()
    async throws
  {
    let engine = ScriptedEngine(
      draft: Fixture.draft(segments: [
        Fixture.segment(0, "Ask Lann."), Fixture.segment(1, "Lann again."),
      ]))
    let pipeline = pipeline(engine)
    let noteID = try await record(with: pipeline)

    let correction = try #require(
      try await pipeline.correct(noteID: noteID, heard: "Lann", meant: "Lan"))
    try await pipeline.undo(correction)

    let note = try #require(try storedNote(noteID))
    #expect(note.segments.sorted { $0.id < $1.id }.map(\.text) == ["Ask Lann.", "Lann again."])
    #expect(try learnedTerms().isEmpty)
  }

  @Test @MainActor func undoingACorrectionKeepsATermLearnedBefore() async throws {
    let engine = ScriptedEngine(draft: Self.draft("Ask Minhh, then minhh."))
    let pipeline = pipeline(engine)
    let noteID = try await record(with: pipeline)

    try await pipeline.correct(noteID: noteID, heard: "Minhh", meant: "Minh")
    let second = try #require(
      try await pipeline.correct(noteID: noteID, heard: "minhh", meant: "Minh"))
    try await pipeline.undo(second)

    let note = try #require(try storedNote(noteID))
    #expect(note.segments.first?.text == "Ask Minh, then minhh.")
    #expect(try learnedTerms() == ["Minh"])
  }

  @Test @MainActor func aWordTheSegmentDoesNotContainChangesAndLearnsNothing() async throws {
    let engine = ScriptedEngine(draft: Self.draft("Send the deck."))
    let pipeline = pipeline(engine)
    let noteID = try await record(with: pipeline)

    try await pipeline.correct(noteID: noteID, heard: "Lann", meant: "Lan")
    try await pipeline.correct(noteID: UUID(), heard: "deck", meant: "Deck")

    #expect(try learnedTerms().isEmpty)
    let note = try #require(try storedNote(noteID))
    #expect(note.segments.first?.text == "Send the deck.")
  }

  @Test @MainActor func aCorrectionChangesEveryPlaceTheNoteShowsTheWord() async throws {
    let (pipeline, noteID) = try await recordMisheard()

    try await pipeline.correct(noteID: noteID, heard: "Lann", meant: "Lan")

    let note = try #require(try storedNote(noteID))
    #expect(note.title == "Deck for Lan")
    #expect(note.oneLiner == "Lan wants the deck by Friday.")
    #expect(note.segments.first?.text == "Send Lan the deck by Friday, Lana runs the review.")
    let toDo = try #require(note.orderedItems.first)
    #expect(toDo.title == "Send Lan the deck")
    #expect(toDo.details == "Lan needs it before the review.")
    #expect(toDo.text == "Send Lan the deck.")
    #expect(toDo.wristText == "Deck to Lan")
    #expect(toDo.isInReminders, "the reminder is left as it is; the stored Item changes")
    #expect(note.orderedItems.last?.text == "Lana runs the review.")
    #expect(
      note.sections == [NoteSection(heading: "Lann", text: "- Lan owns the deck.\n- Lana reviews.")]
    )
  }

  @Test @MainActor func theMatchesCountedAreTheOnesTheCorrectionChangesOnScreen() async throws {
    let (pipeline, noteID) = try await recordMisheard()
    let note = try #require(try storedNote(noteID))

    // The transcript, title, one-liner, section, and the to-do's title and
    // details; not its sentence or what the Watch shows, nor the heading.
    #expect(note.correctionMatches(of: " Lann ") == 6)
    #expect(note.correctionMatches(of: "Lana") == 3)
    #expect(note.correctionMatches(of: "Lan") == 0, "a word only inside another is no match")

    try await pipeline.correct(noteID: noteID, heard: "Lann", meant: "Lan")

    let corrected = try #require(try storedNote(noteID))
    #expect(corrected.title == "Deck for Lan")
    #expect(corrected.correctionMatches(of: "Lann") == 0)
  }

  @Test @MainActor func undoingACorrectionPutsBackEveryPlaceItChanged() async throws {
    let (pipeline, noteID) = try await recordMisheard()

    let correction = try #require(
      try await pipeline.correct(noteID: noteID, heard: "Lann", meant: "Lan"))
    try await pipeline.undo(correction)

    let note = try #require(try storedNote(noteID))
    #expect(note.title == Self.misheard.title)
    #expect(note.oneLiner == Self.misheard.oneLiner)
    #expect(note.segments.first?.text == Self.misheard.segments.first?.text)
    let toDo = try #require(note.orderedItems.first)
    #expect(toDo.title == "Send Lann the deck")
    #expect(toDo.details == "Lann needs it before the review.")
    #expect(toDo.text == "Send Lann the deck.")
    #expect(toDo.wristText == "Deck to Lann")
    #expect(note.sections == Self.misheardSections)
    #expect(try learnedTerms().isEmpty)
  }

  @Test func theKeywordListIsCappedAtFiftyAndSanitisedFromEveryGroup() async throws {
    let engine = ScriptedEngine(draft: Self.draft("Ask Minhh."))
    let vocabulary =
      ["<Kubernetes>", "Lan\nNguyen", "lan nguyen", " "] + (1...60).map { "term\($0)" }
    let pipeline = pipeline(engine, profile: Profile(name: "Huy", vocabulary: vocabulary))
    let noteID = try await record(with: pipeline)
    try await pipeline.correct(noteID: noteID, heard: "Minhh", meant: "Minh")
    try await record(with: pipeline)

    let keywords = try #require(await engine.inputs.last).vocabulary
    #expect(keywords.count == 50)
    #expect(Array(keywords.prefix(4)) == ["Huy", "Kubernetes", "Lan Nguyen", "term1"])
    #expect(keywords.allSatisfy { !$0.contains("<") && !$0.contains(">") && !$0.contains("\n") })
    #expect(Set(keywords.map { $0.lowercased() }).count == 50)
  }

  @Test @MainActor func theNewestLearnedTermsComeFirstWhenThereAreTooManyToSend() async throws {
    let engine = ScriptedEngine(
      draft: Self.draft(
        (1...60).map { "word\($0)" }.joined(separator: " ")))
    let clock = Changeable(Date(timeIntervalSince1970: 1_000))
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [],
      now: { clock.current }
    )
    let noteID = try await record(with: pipeline)
    for number in 1...60 {
      clock.current += 1
      try await pipeline.correct(
        noteID: noteID, heard: "word\(number)", meant: "Word\(number)")
    }
    try await record(with: pipeline)

    let keywords = try #require(await engine.inputs.last).vocabulary
    #expect(keywords.count == 50)
    #expect(keywords.first == "Word60")
    #expect(keywords.last == "Word11")
  }
}
