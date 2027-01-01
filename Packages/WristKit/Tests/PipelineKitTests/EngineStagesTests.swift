import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// One Engine's stages, scripted: each stage hears or writes, or fails with
/// the error it is given.
actor FakeStage: Transcriber, NoteWriter, SectionsWriter {
  nonisolated let name: EngineName
  private let transcriptionFailure: EngineError?
  private let writingFailure: (any Error)?
  /// What it hears in every Segment; nil when it returns no Segment.
  private let heard: String?
  private(set) var transcribed = 0
  private(set) var written = 0
  private(set) var sectionsWritten = 0

  init(
    _ name: EngineName, hearing heard: String? = "Send the deck.",
    transcriptionFailure: EngineError? = nil, writingFailure: (any Error)? = nil
  ) {
    self.name = name
    self.heard = heard
    self.transcriptionFailure = transcriptionFailure
    self.writingFailure = writingFailure
  }

  func transcribe(_ input: EngineInput) async throws -> Transcription {
    transcribed += 1
    if let transcriptionFailure { throw transcriptionFailure }
    return Transcription(
      segments: input.segments.compactMap { segment in
        heard.map {
          Segment(
            id: segment.id, startMilliseconds: segment.startMilliseconds,
            durationMilliseconds: segment.durationMilliseconds, text: $0)
        }
      },
      usage: Usage(audioSeconds: name == .openAI ? 1 : 0, tokensByModel: [:]))
  }

  nonisolated func checkCanWrite(_ input: EngineInput) throws {}

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    written += 1
    if let writingFailure { throw writingFailure }
    return EngineResult(
      draft: Fixture.draft(
        title: "Written by \(name.rawValue)",
        items: [Fixture.item(.commitment, "Send the deck.")], segments: transcript),
      usage: .none)
  }

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
    sectionsWritten += 1
    return SectionsResult(
      sections: input.template.sections.map {
        NoteSection(heading: $0.heading, text: "- About \($0.heading).")
      }, usage: .none)
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult { throw EngineError.refused }
}

/// An error of Apple's framework that is not an `EngineError`.
struct AppleFrameworkError: Error {}

/// The stages of making a Note chosen apart (ADR-0004): each setting, each
/// reason Apple falls back to OpenAI, a missing key, and where each stage ran.
@Suite struct EngineStagesTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  /// A pipeline whose Engine is what `settings` makes of `apple` and
  /// `openAI` on an iPhone that can or cannot run Apple's stages.
  func pipeline(
    settings: EngineSettings = EngineSettings(), apple: FakeStage, openAI: FakeStage,
    key: OpenAISetup, device: Changeable<AppleCapabilities> = Changeable(.everything),
    heard: Changeable<[SpokenLanguage]> = Changeable([]),
    templates: TemplateSettings = TemplateSettings(), destinations: [any Destination] = [],
    watch: FakeWatch? = nil, notifier: FakeNotifier? = nil
  ) -> NotePipeline {
    let selection = EngineSelection(
      openAI: key, settings: { settings }, apple: { device.current },
      appleEngine: { language in
        heard.current.append(language)
        return apple
      },
      openAIEngine: { try $0.isReady() ? openAI : nil })
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { () throws(EngineSelection.Block) in try selection.engine() },
      destinations: destinations, templates: { templates }, interfaceLanguage: { .english },
      watch: watch, notifier: notifier)
  }

  static func key(saved: Bool) throws -> OpenAISetup {
    let setup = OpenAISetup(keyStore: InMemoryKeyStore())
    if saved { try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key") }
    return setup
  }

  func record(_ pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 2, mode: .memo)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  @MainActor func note(_ noteID: UUID) throws -> Note {
    try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
  }

  @Test @MainActor func automaticWithoutAKeyMakesTheNoteOnTheIPhoneAndSaysSo() async throws {
    let apple = FakeStage(.apple)
    let openAI = FakeStage(.openAI)
    let pipeline = pipeline(apple: apple, openAI: openAI, key: try Self.key(saved: false))

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.title == "Written by apple")
    #expect(note.stages == NoteStages(transcription: .apple, writing: .apple))
    #expect(note.problem == nil)
    #expect(await openAI.transcribed == 0)
    #expect(await openAI.written == 0)
  }

  /// #107: a Vietnamese Recording on an English-interface iPhone came back
  /// as English nonsense from Apple's transcriber. With a key, Automatic
  /// sends the audio to OpenAI, whatever the interface or spoken language.
  @Test @MainActor func automaticWithAKeyTranscribesWithOpenAIOnAnEnglishInterface() async throws {
    let apple = FakeStage(.apple)
    let openAI = FakeStage(.openAI)
    let pipeline = pipeline(
      settings: EngineSettings(spokenLanguage: .english), apple: apple, openAI: openAI,
      key: try Self.key(saved: true))

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.stages == NoteStages(transcription: .openAI, writing: .apple))
    #expect(note.usage.audioSeconds == 1)
    #expect(await apple.transcribed == 0)
    #expect(await openAI.transcribed == 1)
  }

  @Test @MainActor func onDeviceTranscriptionHearsTheSpokenLanguageTheWearerChose() async throws {
    let heard = Changeable<[SpokenLanguage]>([])
    let apple = FakeStage(.apple)
    let pipeline = pipeline(
      settings: EngineSettings(transcription: .apple, spokenLanguage: .vietnamese),
      apple: apple, openAI: FakeStage(.openAI), key: try Self.key(saved: true), heard: heard)

    let note = try note(try await record(pipeline))

    #expect(note.stages == NoteStages(transcription: .apple, writing: .apple))
    #expect(await apple.transcribed == 1)
    #expect(heard.current == [.vietnamese])
  }

  static let fallbackReasons: [EngineError] = [
    .unsupportedLanguage, .modelUnavailable, .incomplete(reason: "context"), .refused,
    .malformedResponse,
  ]

  @Test(arguments: fallbackReasons)
  @MainActor func aFailedAppleWritingRunsAgainOnOpenAI(_ reason: EngineError) async throws {
    let apple = FakeStage(.apple, writingFailure: reason)
    let pipeline = pipeline(
      apple: apple, openAI: FakeStage(.openAI), key: try Self.key(saved: true))

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.title == "Written by openAI")
    #expect(note.stages == NoteStages(transcription: .openAI, writing: .openAI))
  }

  /// An error Foundation Models throws of its own, such as one for
  /// concurrent requests, and a cancellation it raises while the Note's task
  /// was not cancelled: "any error the Apple stage throws" (ADR-0004).
  static let errorsOfAppleItself: [any Error] = [AppleFrameworkError(), CancellationError()]

  @Test(arguments: 0..<errorsOfAppleItself.count)
  @MainActor func anyErrorOfTheAppleWritingRunsAgainOnOpenAI(_ index: Int) async throws {
    let apple = FakeStage(.apple, writingFailure: Self.errorsOfAppleItself[index])
    let pipeline = pipeline(
      apple: apple, openAI: FakeStage(.openAI), key: try Self.key(saved: true))

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.stages == NoteStages(transcription: .openAI, writing: .openAI))
  }

  /// Two imports at once: each Note Apple fails to write is written on OpenAI.
  @Test @MainActor func concurrentNotesEachFallBackToOpenAI() async throws {
    let apple = FakeStage(.apple, writingFailure: AppleFrameworkError())
    let openAI = FakeStage(.openAI)
    let pipeline = pipeline(apple: apple, openAI: openAI, key: try Self.key(saved: true))

    async let first = record(pipeline)
    async let second = record(pipeline)
    let noteIDs = try await [first, second]

    for noteID in noteIDs {
      let note = try note(noteID)
      #expect(note.status == .ready)
      #expect(note.stages == NoteStages(transcription: .openAI, writing: .openAI))
    }
    #expect(await openAI.written == 2)
  }

  @Test @MainActor func whereAppleIntelligenceCannotRunOpenAIWritesFromTheStart() async throws {
    let apple = FakeStage(.apple)
    let pipeline = pipeline(
      apple: apple, openAI: FakeStage(.openAI), key: try Self.key(saved: true),
      device: Changeable(
        AppleCapabilities(transcription: true, writing: .unavailable(.modelNotReady))))

    let note = try note(try await record(pipeline))

    #expect(note.stages == NoteStages(transcription: .openAI, writing: .openAI))
    #expect(await apple.written == 0)
  }

  @Test @MainActor func withoutAKeyAFailedAppleStageKeepsTheRecordingAndSaysWhy() async throws {
    let unsupported = pipeline(
      apple: FakeStage(.apple, transcriptionFailure: .unsupportedLanguage),
      openAI: FakeStage(.openAI), key: try Self.key(saved: false))
    let notReady = pipeline(
      apple: FakeStage(.apple, writingFailure: EngineError.modelUnavailable),
      openAI: FakeStage(.openAI),
      key: try Self.key(saved: false))

    let failed = try note(try await record(unsupported))
    let waiting = try note(try await record(notReady))

    #expect(failed.status == .failed)
    #expect(failed.problem == .languageNotSupported)
    #expect(failed.recording?.hasAudio == true)
    #expect(waiting.status == .queued)
    #expect(waiting.retryAt != nil)
    #expect(waiting.problem == .modelNotReady)
    #expect(waiting.recording?.hasAudio == true)
  }

  @Test @MainActor func aRecordingWaitsUntilAStageCanRunThenIsMade() async throws {
    let key = try Self.key(saved: false)
    let device = Changeable(
      AppleCapabilities(transcription: true, writing: .unavailable(.deviceNotEligible)))
    let apple = FakeStage(.apple)
    let pipeline = pipeline(apple: apple, openAI: FakeStage(.openAI), key: key, device: device)

    let noteID = try await record(pipeline)
    #expect(try note(noteID).status == .queued)
    #expect(await apple.transcribed == 0)

    try key.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key")
    try await pipeline.processQueuedNotes()

    let note = try note(noteID)
    #expect(note.status == .ready)
    #expect(note.stages == NoteStages(transcription: .openAI, writing: .openAI))
  }

  @Test @MainActor func appleNeverFallsBackEvenWithAKey() async throws {
    let openAI = FakeStage(.openAI)
    let pipeline = pipeline(
      settings: EngineSettings(transcription: .apple, writing: .apple),
      apple: FakeStage(.apple, writingFailure: EngineError.refused), openAI: openAI,
      key: try Self.key(saved: true))

    let note = try note(try await record(pipeline))

    #expect(note.status == .failed)
    #expect(note.problem == .refused)
    #expect(await openAI.transcribed == 0)
    #expect(await openAI.written == 0)
  }

  @Test(arguments: [
    (
      StageSetting.openAI, WritingSetting.apple,
      NoteStages(transcription: .openAI, writing: .apple)
    ),
    (.apple, .openAI, NoteStages(transcription: .apple, writing: .openAI)),
    (.openAI, .openAI, NoteStages(transcription: .openAI, writing: .openAI)),
    (.apple, .apple, NoteStages(transcription: .apple, writing: .apple)),
  ])
  @MainActor func eachSettingRunsItsStagesWhereChosen(
    _ transcription: StageSetting, _ writing: WritingSetting, _ stages: NoteStages
  ) async throws {
    let pipeline = pipeline(
      settings: EngineSettings(transcription: transcription, writing: writing),
      apple: FakeStage(.apple), openAI: FakeStage(.openAI), key: try Self.key(saved: true))

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.stages == stages)
  }

  @Test @MainActor func openAIWithoutAKeyWaits() async throws {
    let apple = FakeStage(.apple)
    let pipeline = pipeline(
      settings: EngineSettings(transcription: .openAI), apple: apple, openAI: FakeStage(.openAI),
      key: try Self.key(saved: false))

    let note = try note(try await record(pipeline))

    #expect(note.status == .queued)
    #expect(note.recording?.hasAudio == true)
    #expect(await apple.transcribed == 0)
  }

  // MARK: - A Template's sections (#96)

  static let withStandUp = TemplateSettings(modeDefaults: [.memo: .standUp])

  @Test @MainActor func aReWriteIsWrittenByOpenAIWhereAppleWritesTheNote() async throws {
    let apple = FakeStage(.apple)
    let openAI = FakeStage(.openAI)
    let pipeline = pipeline(
      apple: apple, openAI: openAI, key: try Self.key(saved: true), templates: Self.withStandUp)
    let noteID = try await record(pipeline)
    #expect(try !note(noteID).sections.isEmpty)

    try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))

    let note = try note(noteID)
    #expect(
      note.sections.map(\.heading)
        == Template.builtIn(.brainstorm, in: .english)?.sections.map(\.heading))
    #expect(note.title == "Written by apple")
    #expect(note.stages?.writing == .apple)
    #expect(note.stages?.sections == .openAI)
    #expect(await openAI.sectionsWritten == 2)
    #expect(await apple.sectionsWritten == 0)
  }

  /// What keeps OpenAI from writing a Template's sections: the setting, no
  /// key, or a key waiting for agreement.
  static let sectionsStopped: [(WritingSetting, key: Bool, agreed: Bool, SectionsBlock)] = [
    (.apple, true, true, .writingIsApple),
    (.transcriptOnly, true, true, .writingIsOff),
    (.automatic, false, false, .engine(.openAIKeyNeeded)),
    (.automatic, true, false, .engine(.openAIAgreementNeeded)),
  ]

  @Test(arguments: 0..<sectionsStopped.count)
  @MainActor func aReWriteOpenAIMayNotWriteSaysWhyAndKeepsTheSections(_ index: Int) async throws {
    let (writing, hasKey, agreed, block) = Self.sectionsStopped[index]
    let openAI = FakeStage(.openAI)
    let noteID = try await record(
      pipeline(
        apple: FakeStage(.apple), openAI: openAI, key: try Self.key(saved: true),
        templates: Self.withStandUp))
    let sections = try note(noteID).sections
    let keys = InMemoryKeyStore()
    let setup = OpenAISetup(keyStore: keys)
    if hasKey { try setup.accept(OpenAIDisclosure.current(), key: "sk-test-not-a-real-key") }
    if hasKey && !agreed { try keys.set("0", for: "openai.disclosure") }
    let brainstorm = try #require(Template.builtIn(.brainstorm, in: .english))
    let stopped = pipeline(
      settings: EngineSettings(transcription: .apple, writing: writing),
      apple: FakeStage(.apple), openAI: openAI, key: setup)

    await #expect(throws: RewriteError.blocked(block)) {
      try await stopped.rewrite(noteID: noteID, with: .template(.brainstorm))
    }
    await #expect(throws: RewriteError.blocked(block)) {
      try await stopped.preview(noteID: noteID, template: brainstorm)
    }

    let note = try note(noteID)
    #expect(!sections.isEmpty)
    #expect(note.sections == sections)
    #expect(note.appliedTemplate?.id == .standUp)
    #expect(await openAI.sectionsWritten == 1, "only the first Note's")
  }

  @Test(arguments: [(WritingSetting.automatic, false), (.apple, true)])
  @MainActor func aNoteOpenAIMayNotWriteSectionsForIsMadeWithoutThem(
    _ writing: WritingSetting, _ hasKey: Bool
  ) async throws {
    let openAI = FakeStage(.openAI)
    let pipeline = pipeline(
      settings: EngineSettings(transcription: .apple, writing: writing),
      apple: FakeStage(.apple), openAI: openAI, key: try Self.key(saved: hasKey),
      templates: Self.withStandUp)

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.items?.count == 1)
    #expect(note.lacksSections)
    #expect(note.appliedTemplate?.id == .standUp)
    #expect(note.stages?.sections == nil)
    #expect(await openAI.sectionsWritten == 0)
  }

  // MARK: - Transcript Only (#126)

  @Test @MainActor func transcriptOnlyKeepsTheTranscriptAndWritesNothing() async throws {
    let heard = "One two three four five six seven eight nine ten."
    let apple = FakeStage(.apple, hearing: heard)
    let openAI = FakeStage(.openAI, hearing: heard)
    let notion = ScriptedDestination("notion")
    let watch = FakeWatch()
    let pipeline = pipeline(
      settings: EngineSettings(transcription: .apple, writing: .transcriptOnly),
      apple: apple, openAI: openAI, key: try Self.key(saved: true), templates: Self.withStandUp,
      destinations: [notion], watch: watch)

    let note = try note(try await record(pipeline))

    #expect(note.status == .ready)
    #expect(note.segments.allSatisfy { $0.text == heard })
    #expect(note.isTranscriptOnly)
    #expect(!note.heardNothing)
    #expect(!note.lacksSections, "the Wearer chose to have none")
    #expect(note.title == "One two three four five six seven eight…")
    #expect(note.oneLiner.isEmpty && note.orderedItems.isEmpty && note.sections.isEmpty)
    #expect(note.problem == nil)
    #expect(note.stages == NoteStages(transcription: .apple, writing: nil))
    #expect(await apple.written + openAI.written == 0)
    #expect(await openAI.transcribed + openAI.sectionsWritten == 0)
    #expect(notion.deliveries.map(\.title) == [note.title])
    #expect(watch.notes.first?.title == note.title)
  }

  @Test @MainActor func aTranscriptOnlyNoteIsWrittenLaterOnceWritingAllowsIt() async throws {
    let key = try Self.key(saved: true)
    let openAI = FakeStage(.openAI)
    let noteID = try await record(
      pipeline(
        settings: EngineSettings(writing: .transcriptOnly), apple: FakeStage(.apple),
        openAI: openAI, key: key))

    try await pipeline(apple: FakeStage(.apple), openAI: openAI, key: key)
      .rewrite(noteID: noteID, with: .template(.standUp))

    let note = try note(noteID)
    #expect(!note.sections.isEmpty)
    #expect(!note.isTranscriptOnly)
    #expect(note.title.hasPrefix("Send the deck."))
  }

  // MARK: - No words (#123)

  @Test(arguments: ["", " \n ", "…", ". - ,", "Um… uh, um.", "Ừm, à…", nil])
  @MainActor func aTranscriptWithoutWordsIsNeverWritten(_ heard: String?) async throws {
    let apple = FakeStage(.apple, hearing: heard)
    let openAI = FakeStage(.openAI, hearing: heard)
    let notion = ScriptedDestination("notion")
    let watch = FakeWatch()
    let notifier = FakeNotifier()
    let pipeline = pipeline(
      apple: apple, openAI: openAI, key: try Self.key(saved: true), templates: Self.withStandUp,
      destinations: [notion], watch: watch, notifier: notifier)

    let note = try note(try await record(pipeline))

    #expect(note.heardNothing)
    #expect(note.title == "")
    #expect(note.items?.isEmpty == true)
    #expect(await apple.written + openAI.written == 0)
    #expect(await apple.sectionsWritten + openAI.sectionsWritten == 0)
    #expect(notion.deliveries.isEmpty)
    #expect(notifier.posted.isEmpty)
    #expect(watch.notes.count == 1, "the Watch hears that it is done")
    #expect(watch.notes.first?.heardNothing == true)
    #expect(!note.isDeliveryPending)
    #expect(note.recording?.hasAudio == true)
  }
}

extension AppleCapabilities {
  /// An iPhone that runs both stages on device.
  static let everything = AppleCapabilities(transcription: true, writing: .available)
}
