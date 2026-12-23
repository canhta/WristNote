import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Synchronization
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// An Engine that fails with each scripted error in turn, then makes the Note.
actor FlakyEngine: Engine {
  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  private var failures: [any Error]
  private let draft: NoteDraft
  private(set) var inputs: [EngineInput] = []

  init(failures: [any Error], draft: NoteDraft) {
    self.failures = failures
    self.draft = draft
  }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    throw EngineError.refused
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    inputs.append(input)
    if !failures.isEmpty { throw failures.removeFirst() }
    return EngineResult(draft: draft, usage: Usage(audioSeconds: 1, tokensByModel: [:]))
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    throw EngineError.refused
  }
}

@Suite struct BackoffScheduleTests {
  @Test func theWaitDoublesFromAMinuteToAnHourAndThenTheNoteFails() {
    let schedule = BackoffSchedule.standard
    let waits = (1...10).map { schedule.delay(afterAttempt: $0) }
    #expect(waits == [60, 120, 240, 480, 960, 1920, 3600, 3600, 3600, nil])
  }
}

/// A Note the Engine cannot make for lack of a network waits and tries again,
/// even across a relaunch; a failed Note is retried by the Wearer.
@Suite struct OfflineRetryTests {
  static let start = Date(timeIntervalSince1970: 1_800_000_000)

  let directory: URL
  let clock = Changeable(OfflineRetryTests.start)
  let reported = FakeWatch()

  init() throws {
    directory = try Fixture.directory()
  }

  func container(_ name: String = "store") throws -> ModelContainer {
    try ModelContainer(
      for: NoteStore.schema,
      configurations: ModelConfiguration(
        url: directory.appending(path: "\(name).store"), cloudKitDatabase: .none)
    )
  }

  func pipeline(
    _ container: ModelContainer,
    engine: any Engine,
    destinations: [any Destination] = [],
    backoff: BackoffSchedule = .standard
  ) -> NotePipeline {
    let clock = clock
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: destinations,
      backoff: backoff,
      now: { clock.current },
      watch: reported
    )
  }

  func record(_ pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 2)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  @MainActor func note(_ noteID: UUID, in container: ModelContainer) throws -> Note {
    try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
  }

  func advance(_ seconds: TimeInterval) {
    clock.current = clock.current.addingTimeInterval(seconds)
  }

  static func draft() -> NoteDraft {
    Fixture.draft(items: [Fixture.item(.commitment, "Send the deck.")])
  }

  @Test @MainActor func aNoteTheEngineCannotReachTheNetworkForIsQueuedWithItsAudioKept()
    async throws
  {
    let container = try container()
    let engine = FlakyEngine(failures: [EngineError.network], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)

    let noteID = try await record(pipeline)

    let note = try note(noteID, in: container)
    #expect(note.status == .queued)
    #expect(note.retryAt == Self.start.addingTimeInterval(60))
    #expect(note.recording?.hasAudio == true)
    #expect(reported.statuses == [.processing, .queued])
  }

  @Test @MainActor func aChunkArrivingDuringTheBackoffJoinsTheNoteWithoutCuttingItShort()
    async throws
  {
    let container = try container()
    let engine = FlakyEngine(
      failures: [EngineError.serviceUnavailable(status: 503)], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[2])
    advance(24 * 60 * 60)
    try await pipeline.finishStalledRecordings()

    try await pipeline.receive(chunks[1])
    #expect(try note(noteID, in: container).status == .queued)
    #expect(await engine.inputs.count == 1)

    advance(60)
    try await pipeline.processQueuedNotes()
    #expect(try note(noteID, in: container).status == .ready)
    #expect(try note(noteID, in: container).isPartial == false)
    #expect(await engine.inputs.count == 2)
  }

  @Test @MainActor func theWaitGrowsAndTheNoteIsMadeOnALaterAttempt() async throws {
    let container = try container()
    let destination = ScriptedDestination("files")
    let engine = FlakyEngine(
      failures: [EngineError.network, EngineError.serviceUnavailable(status: 503)],
      draft: Self.draft())
    let pipeline = pipeline(container, engine: engine, destinations: [destination])
    let noteID = try await record(pipeline)

    advance(59)
    try await pipeline.processQueuedNotes()
    #expect(await engine.inputs.count == 1)
    #expect(try note(noteID, in: container).status == .queued)

    advance(1)
    try await pipeline.processQueuedNotes()
    #expect(await engine.inputs.count == 2)
    let second = try note(noteID, in: container)
    #expect(second.status == .queued)
    #expect(second.retryAt == clock.current.addingTimeInterval(120))

    advance(120)
    try await pipeline.processQueuedNotes()
    let note = try note(noteID, in: container)
    #expect(note.status == .ready)
    #expect(note.retryAt == nil)
    #expect(note.title == "Send the deck")
    #expect(destination.deliveries.map(\.noteID) == [noteID])
  }

  @Test @MainActor func aNoteFailsOnceTheAttemptsAreUsedUp() async throws {
    let container = try container()
    let engine = FlakyEngine(
      failures: Array(repeating: EngineError.network, count: 5), draft: Self.draft())
    let pipeline = pipeline(
      container, engine: engine, backoff: BackoffSchedule(base: 10, cap: 20, maxAttempts: 3))
    let noteID = try await record(pipeline)

    advance(10)
    try await pipeline.processQueuedNotes()
    #expect(try note(noteID, in: container).retryAt == clock.current.addingTimeInterval(20))
    advance(20)
    try await pipeline.processQueuedNotes()

    let note = try note(noteID, in: container)
    #expect(note.status == .failed)
    #expect(note.retryAt == nil)
    #expect(await engine.inputs.count == 3)
    #expect(reported.statuses.last == .failed)
  }

  @Test @MainActor func anErrorMoreWaitingCannotFixFailsTheNoteAtOnce() async throws {
    let container = try container()
    let engine = FlakyEngine(failures: [EngineError.invalidKey], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)

    let noteID = try await record(pipeline)

    #expect(try note(noteID, in: container).status == .failed)
    #expect(try note(noteID, in: container).retryAt == nil)
  }

  @Test @MainActor func theWaitSurvivesARelaunch() async throws {
    let engine = FlakyEngine(failures: [EngineError.network], draft: Self.draft())
    let noteID: UUID
    do {
      let pipeline = pipeline(try container(), engine: engine)
      noteID = try await record(pipeline)
    }

    let relaunched = try container()
    let pipeline = pipeline(relaunched, engine: engine)
    try await pipeline.resumeStoredRecordings()
    try await pipeline.processQueuedNotes()
    #expect(await engine.inputs.count == 1)
    #expect(try note(noteID, in: relaunched).status == .queued)

    advance(60)
    try await pipeline.processQueuedNotes()
    #expect(try note(noteID, in: relaunched).status == .ready)
  }

  @Test @MainActor func aNoteInterruptedMidEngineCallIsQueuedAgainAfterARelaunch() async throws {
    let engine = FlakyEngine(failures: [], draft: Self.draft())
    let noteID = UUID()
    do {
      let container = try container()
      let note = Note(id: noteID)
      note.status = .processing
      note.recording = Recording(
        mode: .memo, durationMilliseconds: 400, audioFileName: "\(noteID.uuidString).m4a")
      container.mainContext.insert(note)
      try container.mainContext.save()
      let audio = directory.appending(path: "audio")
      try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
      try Fixture.writeTone(
        to: audio.appending(path: "\(noteID.uuidString).m4a"), milliseconds: 400)
    }

    let relaunched = try container()
    let pipeline = pipeline(relaunched, engine: engine)
    try await pipeline.resumeStoredRecordings()
    try await pipeline.processQueuedNotes()

    #expect(try note(noteID, in: relaunched).status == .ready)
  }

  @Test @MainActor func retryOnAFailedNoteReprocessesItsStoredAudioToReady() async throws {
    let container = try container()
    let engine = FlakyEngine(failures: [EngineError.invalidKey], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)
    let noteID = try await record(pipeline)
    #expect(try note(noteID, in: container).status == .failed)

    try await pipeline.retry(noteID: noteID)

    let note = try note(noteID, in: container)
    #expect(note.status == .ready)
    #expect(note.title == "Send the deck")
    let inputs = await engine.inputs
    #expect(inputs.count == 2)
    #expect(inputs[1].noteID == noteID)
    #expect(inputs[1].durationMilliseconds == inputs[0].durationMilliseconds)
    #expect(reported.statuses == [.processing, .failed, .processing])
  }

  @Test @MainActor func aNoteWhoseKeyWasRefusedIsMadeAgainOnceAKeyIsSaved() async throws {
    let container = try container()
    let engine = FlakyEngine(failures: [EngineError.invalidKey], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)
    let noteID = try await record(pipeline)
    #expect(try note(noteID, in: container).problem == .keyProblem)

    try await pipeline.engineBecameReady()

    #expect(try note(noteID, in: container).status == .ready)
  }

  /// The clock looks at queued Notes every minute; each report is a transfer
  /// to the Watch.
  @Test @MainActor func aBlockedNoteIsReportedOnlyWhenItsBlockChanges() async throws {
    let block = Changeable<EngineSelection.Block?>(.openAIKeyNeeded)
    let engine = FlakyEngine(failures: [EngineError.invalidKey], draft: Self.draft())
    let pipeline = NotePipeline(
      modelContainer: try container(),
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { () throws(EngineSelection.Block) in
        if let block = block.current { throw block }
        return engine
      },
      destinations: [],
      watch: reported
    )
    let noteID = try await record(pipeline)
    for _ in 0..<3 { try await pipeline.processQueuedNotes() }
    #expect(reported.statuses == [.queued])

    block.current = .openAIAgreementNeeded
    for _ in 0..<3 { try await pipeline.processQueuedNotes() }
    #expect(reported.statuses == [.queued, .queued])

    block.current = nil
    try await pipeline.processQueuedNotes()
    block.current = .openAIAgreementNeeded
    try await pipeline.retry(noteID: noteID)
    #expect(reported.statuses == [.queued, .queued, .processing, .failed, .queued])
  }

  @Test @MainActor func aNoteThatFailedForAnotherReasonWaitsForRetry() async throws {
    let container = try container()
    let engine = FlakyEngine(failures: [EngineError.refused], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)
    let noteID = try await record(pipeline)
    #expect(try note(noteID, in: container).status == .failed)

    try await pipeline.engineBecameReady()

    #expect(try note(noteID, in: container).status == .failed)
    #expect(await engine.inputs.count == 1)
  }

  @Test @MainActor func retryRestartsTheBackoffOfANoteThatRanOutOfAttempts() async throws {
    let container = try container()
    let engine = FlakyEngine(
      failures: [EngineError.network, EngineError.network], draft: Self.draft())
    let pipeline = pipeline(
      container, engine: engine, backoff: BackoffSchedule(base: 10, cap: 10, maxAttempts: 2))
    let noteID = try await record(pipeline)
    advance(10)
    try await pipeline.processQueuedNotes()
    #expect(try note(noteID, in: container).status == .failed)

    try await pipeline.retry(noteID: noteID)

    #expect(try note(noteID, in: container).status == .ready)
  }

  @Test @MainActor func retryOnANoteThatIsNotFailedDoesNothing() async throws {
    let container = try container()
    let engine = FlakyEngine(failures: [], draft: Self.draft())
    let pipeline = pipeline(container, engine: engine)
    let noteID = try await record(pipeline)

    try await pipeline.retry(noteID: noteID)

    #expect(await engine.inputs.count == 1)
  }
}
