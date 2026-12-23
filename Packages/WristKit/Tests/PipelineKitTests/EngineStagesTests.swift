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
actor FakeStage: Transcriber, NoteWriter {
  nonisolated let name: EngineName
  private let transcriptionFailure: EngineError?
  private let writingFailure: (any Error)?
  private(set) var transcribed = 0
  private(set) var written = 0

  init(
    _ name: EngineName, transcriptionFailure: EngineError? = nil,
    writingFailure: (any Error)? = nil
  ) {
    self.name = name
    self.transcriptionFailure = transcriptionFailure
    self.writingFailure = writingFailure
  }

  func transcribe(_ input: EngineInput) async throws -> Transcription {
    transcribed += 1
    if let transcriptionFailure { throw transcriptionFailure }
    return Transcription(
      segments: input.segments.map {
        Segment(
          id: $0.id, startMilliseconds: $0.startMilliseconds,
          durationMilliseconds: $0.durationMilliseconds, text: "Send the deck.")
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

  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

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
    heard: Changeable<[SpokenLanguage]> = Changeable([])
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
      destinations: [])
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
    (StageSetting.openAI, StageSetting.apple, NoteStages(transcription: .openAI, writing: .apple)),
    (.apple, .openAI, NoteStages(transcription: .apple, writing: .openAI)),
    (.openAI, .openAI, NoteStages(transcription: .openAI, writing: .openAI)),
    (.apple, .apple, NoteStages(transcription: .apple, writing: .apple)),
  ])
  @MainActor func eachSettingRunsItsStagesWhereChosen(
    _ transcription: StageSetting, _ writing: StageSetting, _ stages: NoteStages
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
}

extension AppleCapabilities {
  /// An iPhone that runs both stages on device.
  static let everything = AppleCapabilities(transcription: true, writing: .available)
}
