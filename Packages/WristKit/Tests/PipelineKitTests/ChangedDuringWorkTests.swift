import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// What happens to a Note while the pipeline waits on an Engine or a
/// Destination for it: deleted, given more Chunks, or delivered elsewhere.
@Suite struct ChangedDuringWorkTests {
  static let start = Date(timeIntervalSince1970: 1_800_000_000)
  static let items = [
    Fixture.item(.commitment, "Send Lan the deck."),
    Fixture.item(.ask, "Minh wants the budget numbers."),
  ]

  let container: ModelContainer
  let directory: URL
  let clock: Changeable<Date> = Changeable(Self.start)
  let retention = Changeable(AudioRetention.keep)
  let isEngineSetUp = Changeable(true)
  let dataRemoved = Changeable<[UUID]>([])
  /// A Chunk the transport stores while retention is deleting a Note's audio.
  let storedDuringRetention = Changeable<Chunk?>(nil)
  let watch = FakeWatch()
  let notifier = FakeNotifier()
  let gate = Gate()

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  var inbox: ChunkInbox { ChunkInbox(directory: directory.appending(path: "chunks")) }

  func pipeline(_ engine: ScriptedEngine, destinations: [any Destination] = []) -> NotePipeline {
    let (clock, retention, isEngineSetUp) = (clock, retention, isEngineSetUp)
    let (dataRemoved, storedDuringRetention, inbox) = (dataRemoved, storedDuringRetention, inbox)
    return NotePipeline(
      modelContainer: container,
      inbox: inbox,
      audioDirectory: directory.appending(path: "audio"),
      engine: { () throws(EngineSelection.Block) in isEngineSetUp.current ? engine : try needsKey()
      },
      destinations: destinations,
      syncTimeout: SyncTimeout(afterFinal: 20 * 60, withoutFinal: 30 * 60),
      retention: { retention.current },
      now: { clock.current },
      watch: watch,
      notifier: notifier,
      noteDataRemoved: {
        dataRemoved.current.append($0)
        if let chunk = storedDuringRetention.current { try inbox.store(chunk) }
      }
    )
  }

  func engine(_ script: ScriptedEngine.Script? = nil) -> ScriptedEngine {
    ScriptedEngine(
      script
        ?? .result(
          EngineResult(
            draft: Fixture.draft(items: Self.items),
            usage: Usage(audioSeconds: 1, tokensByModel: [:]))))
  }

  /// The Note as stored now, read in a context of its own.
  func storedNote(_ noteID: UUID) throws -> Note? {
    try ModelContext(container).fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    ).first
  }

  func readyNote(through pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 1)
    try await pipeline.receive(chunks[0])
    return chunks[0].metadata.recording.noteID
  }

  /// Receives the first and last of three Chunks and waits out the timeout,
  /// so what follows makes a partial Note.
  func receiveAllButTheMiddle(of chunks: [Chunk], through pipeline: NotePipeline) async throws {
    try await pipeline.receive(chunks[0])
    try await pipeline.receive(chunks[2])
    clock.current = Self.start.addingTimeInterval(21 * 60)
  }

  func expectWhole(_ noteID: UUID) throws {
    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(note.isPartial == false)
    #expect(note.recording?.chunkSequences == [0, 1, 2])
  }

  // MARK: - Deleted

  @Test(arguments: [true, false])
  func aNoteDeletedDuringTheEngineRunStaysGone(theRunSucceeds: Bool) async throws {
    let engine = engine(theRunSucceeds ? nil : .failure)
    await engine.hold(at: gate)
    let files = ScriptedDestination("files")
    let pipeline = pipeline(engine, destinations: [files])
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.recording.noteID

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    try await pipeline.delete(noteID: noteID)
    let reports = watch.reports.count
    dataRemoved.current = []
    await gate.release()
    try await run

    #expect(try storedNote(noteID) == nil)
    #expect(try ModelContext(container).fetchCount(FetchDescriptor<Item>()) == 0)
    #expect(watch.notes.isEmpty)
    #expect(watch.reports.count == reports)
    #expect(notifier.posted.isEmpty)
    #expect(files.deliveries.isEmpty)
    #expect(dataRemoved.current == [noteID], "what the Engine kept after the deletion goes too")
  }

  @Test func aNoteDeletedWhileItIsReWrittenOrPreviewedStaysGone() async throws {
    let engine = engine()
    let pipeline = pipeline(engine)
    let rewritten = try await readyNote(through: pipeline)
    let previewed = try await readyNote(through: pipeline)
    let sent = watch.notes.count
    let template = try #require(Template.builtIn(.brainstorm, in: .english))

    for noteID in [rewritten, previewed] {
      let gate = Gate()
      await engine.hold(at: gate)
      let work = Task {
        if noteID == rewritten {
          try await pipeline.rewrite(noteID: noteID, with: .template(.brainstorm))
        } else {
          _ = try await pipeline.preview(noteID: noteID, template: template)
        }
      }
      await gate.reached()
      try await pipeline.delete(noteID: noteID)
      await gate.release()

      await #expect(throws: RewriteError.noteNotReady) { try await work.value }
      #expect(try storedNote(noteID) == nil)
    }
    #expect(watch.notes.count == sent)
  }

  @Test func aNoteDeletedWhileItIsDeliveredStaysGoneAndGoesNowhereElse() async throws {
    let first = ScriptedDestination("first", takesToDos: true)
    let second = ScriptedDestination("second")
    first.hold(at: gate)
    let pipeline = pipeline(engine(), destinations: [first, second])
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.recording.noteID

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    try await pipeline.delete(noteID: noteID)
    await gate.release()
    try await run

    #expect(try storedNote(noteID) == nil)
    #expect(second.deliveries.isEmpty)
  }

  // MARK: - More Chunks

  @Test(arguments: [AudioRetention.keep, .deleteAfterProcessing])
  func aChunkArrivingDuringTheRunMakesTheNoteWhole(_ choice: AudioRetention) async throws {
    retention.current = choice
    let engine = engine()
    await engine.hold(at: gate)
    let files = ScriptedDestination("files")
    let pipeline = pipeline(engine, destinations: [files])
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)

    async let run: Void = pipeline.finishStalledRecordings()
    await gate.reached()
    try await pipeline.receive(chunks[1])
    await gate.release()
    try await run

    try expectWhole(noteID)
    #expect(files.deliveries.map(\.isPartial) == [false])
    #expect(watch.notes.map(\.isPartial) == [false])
    #expect(try storedNote(noteID)?.recording?.hasAudio == (choice == .keep))
  }

  @Test func aChunkArrivingDuringARunThatFailsMakesTheNoteAgainWhole() async throws {
    let engine = engine(.failure)
    await engine.hold(at: gate)
    let pipeline = pipeline(engine)
    let chunks = try Fixture.chunks(count: 3)
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)

    async let run: Void = pipeline.finishStalledRecordings()
    await gate.reached()
    try await pipeline.receive(chunks[1])
    await gate.release()
    try await run

    let note = try #require(try storedNote(chunks[0].metadata.recording.noteID))
    #expect(note.status == .failed)
    #expect(note.recording?.chunkSequences == [0, 1, 2])
  }

  @Test func aChunkArrivingWhileTheNoteIsQueuedIsInItWhenItIsMade() async throws {
    retention.current = .deleteAfterProcessing
    isEngineSetUp.current = false
    let engine = engine()
    let pipeline = pipeline(engine)
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)
    try await pipeline.finishStalledRecordings()
    #expect(try storedNote(noteID)?.status == .queued)

    try await pipeline.receive(chunks[1])
    isEngineSetUp.current = true
    try await pipeline.processQueuedNotes()

    try expectWhole(noteID)
    #expect(await engine.inputs.count == 1)
  }

  /// The transport stores a Chunk, and tells the Watch it is safe, before
  /// the pipeline hears of it.
  @Test func retentionKeepsAChunkThatIsNotInTheNoteYet() async throws {
    let pipeline = pipeline(engine())
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)
    try await pipeline.finishStalledRecordings()
    #expect(try storedNote(noteID)?.isPartial == true)
    try inbox.store(chunks[1])

    retention.current = .deleteAfterProcessing
    try await pipeline.enforceRetention()
    #expect(try inbox.progress(noteID: noteID)?.receivedSequences == [0, 1, 2])

    try await pipeline.receive(chunks[1])
    try expectWhole(noteID)
    #expect(try inbox.progress(noteID: noteID) == nil)
  }

  /// Every Note stored now, the one with the most of its Recording first.
  func storedNotes() throws -> [Note] {
    try ModelContext(container).fetch(FetchDescriptor<Note>())
      .sorted {
        ($0.recording?.chunkSequences.count ?? 0) > ($1.recording?.chunkSequences.count ?? 0)
      }
  }

  /// The day the audio of a Recording that never became whole may go.
  static let lastDay = start.addingTimeInterval(30 * 24 * 60 * 60)

  @Test func aPartialNoteKeepsItsAudioSoTheRestCanMakeItWhole() async throws {
    retention.current = .deleteAfterProcessing
    let pipeline = pipeline(engine())
    let chunks = try Fixture.chunks(count: 3, startedAt: Self.start)
    let noteID = chunks[0].metadata.recording.noteID
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)
    try await pipeline.finishStalledRecordings()
    clock.current = Self.lastDay.addingTimeInterval(-1)
    try await pipeline.enforceRetention()
    #expect(try storedNote(noteID)?.isPartial == true)
    #expect(try storedNote(noteID)?.recording?.hasAudio == true)

    try await pipeline.receive(chunks[1])

    try expectWhole(noteID)
    #expect(try storedNotes().count == 1)
    #expect(try storedNote(noteID)?.recording?.hasAudio == false)
    #expect(try inbox.progress(noteID: noteID) == nil)
  }

  /// The Watch ended the Recording early, but every Chunk of it is here.
  @Test func aRecordingCutShortWithNothingMissingFollowsTheChoice() async throws {
    retention.current = .deleteAfterProcessing
    let pipeline = pipeline(engine())
    let chunk = try Fixture.chunks(count: 1, startedAt: Self.start)[0]
    let metadata = ChunkMetadata(
      recording: chunk.metadata.recording, sequence: 0, startMilliseconds: 0,
      durationMilliseconds: chunk.metadata.durationMilliseconds, isFinal: true, isPartial: true)

    try await pipeline.receive(Chunk(metadata: metadata, file: chunk.file))

    let note = try #require(try storedNotes().first)
    #expect(note.isPartial)
    #expect(note.recording?.hasAudio == false)
  }

  @Test func aChunkStoredWhileRetentionDeletesTheRestReachesANote() async throws {
    let engine = engine()
    let pipeline = pipeline(engine)
    let chunks = try Fixture.chunks(count: 3, startedAt: Self.start)
    let noteID = chunks[0].metadata.recording.noteID
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)
    try await pipeline.finishStalledRecordings()

    clock.current = Self.lastDay
    retention.current = .deleteAfterProcessing
    storedDuringRetention.current = chunks[1]
    try await pipeline.enforceRetention()
    storedDuringRetention.current = nil
    #expect(try storedNote(noteID)?.recording?.hasAudio == false)
    // The transport says so once it has stored it.
    try await pipeline.receive(chunks[1])
    clock.current = Self.lastDay.addingTimeInterval(31 * 60)
    try await pipeline.finishStalledRecordings()

    let notes = try storedNotes()
    #expect(notes.map(\.status) == [.ready, .ready])
    #expect(notes.map(\.isPartial) == [true, true])
    #expect(notes.map(\.recording?.chunkSequences) == [[0, 2], [1]])
    #expect(notes.first?.id == noteID)
    #expect(notes.last?.recordedAt == Self.start)
    let heard = try #require(await engine.inputs.last)
    #expect(heard.noteID == notes.last?.id)
    #expect(abs(heard.durationMilliseconds - Fixture.chunkMilliseconds) < 100)
  }

  @Test func lateChunksShareOneNoteHoweverOftenTheyAreStored() async throws {
    let engine = engine()
    let pipeline = pipeline(engine)
    let chunks = try Fixture.chunks(count: 5, startedAt: Self.start)
    try await pipeline.receive(chunks[0])
    clock.current = Self.lastDay
    try await pipeline.finishStalledRecordings()
    retention.current = .deleteAfterProcessing
    try await pipeline.enforceRetention()

    try await pipeline.receive(chunks[2])
    clock.current = Self.lastDay.addingTimeInterval(20 * 60)
    try await pipeline.receive(chunks[1])
    // Killed after it was handed to its Note, before it left the first one.
    try inbox.store(chunks[2])
    try await pipeline.resumeStoredRecordings()
    // Killed while it was leaving: the audio goes first.
    try inbox.store(chunks[1])
    try FileManager.default.removeItem(at: inbox.audioFile(for: chunks[1].metadata.key))
    try await pipeline.resumeStoredRecordings()
    // The wait counts from the newest Chunk.
    clock.current = Self.lastDay.addingTimeInterval(40 * 60)
    try await pipeline.finishStalledRecordings()
    #expect(await engine.inputs.count == 1)
    clock.current = Self.lastDay.addingTimeInterval(60 * 60)
    try await pipeline.finishStalledRecordings()
    // The Watch missed a receipt.
    try await pipeline.receive(chunks[2])
    clock.current = Self.lastDay.addingTimeInterval(120 * 60)
    try await pipeline.finishStalledRecordings()

    #expect(try storedNotes().map(\.recording?.chunkSequences) == [[1, 2], [0]])
    #expect(try storedNotes().map(\.status) == [.ready, .ready])
    #expect(await engine.inputs.count == 2)

    // More of it, after that audio is gone too, is not lost either.
    try await pipeline.receive(chunks[3])
    clock.current = Self.lastDay.addingTimeInterval(180 * 60)
    try await pipeline.finishStalledRecordings()
    #expect(
      Set(try storedNotes().map { $0.recording?.chunkSequences ?? [] }) == [[1, 2], [0], [3]])
  }

  @Test func retentionLeavesTheAudioOfANoteStillBeingDelivered() async throws {
    let files = ScriptedDestination("files")
    files.hold(at: gate)
    retention.current = .deleteAfterProcessing
    let pipeline = pipeline(engine(), destinations: [files])
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.recording.noteID

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    try await pipeline.enforceRetention()
    #expect(try storedNote(noteID)?.recording?.hasAudio == true)
    await gate.release()
    try await run

    #expect(try storedNote(noteID)?.recording?.hasAudio == false)
  }

  // MARK: - Resumed at launch

  /// The link takes Chunks before the launch resumes what was stored.
  @Test func aNoteBeingMadeWhenTheLaunchResumesIsMadeOnce() async throws {
    let engine = engine()
    await engine.hold(at: gate)
    let pipeline = pipeline(engine)
    let chunks = try Fixture.chunks(count: 1)

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    try await pipeline.resumeStoredRecordings()
    // The first run stays held until the launch has nothing left to make, or
    // has reached the Engine a second time.
    let isDone = Changeable(false)
    let launch = Task {
      try await pipeline.processQueuedNotes()
      isDone.current = true
    }
    while !isDone.current, await engine.inputs.count < 2 { await Task.yield() }
    await gate.release()
    try await launch.value
    try await run

    #expect(await engine.inputs.count == 1)
    #expect(try storedNote(chunks[0].metadata.recording.noteID)?.status == .ready)
  }

  @Test func aNoteBeingDeliveredWhenTheLaunchResumesIsAnnouncedOnce() async throws {
    let files = ScriptedDestination("files")
    files.hold(at: gate)
    let pipeline = pipeline(engine(), destinations: [files])
    let chunks = try Fixture.chunks(count: 1)

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    let launch = try await start(pipeline) { try await $0.resumeStoredRecordings() }
    await gate.release()
    try await launch.value
    try await run

    #expect(watch.notes.count == 1)
    #expect(notifier.posted.count == 1)
    #expect(files.deliveries.count == 1)
  }

  // MARK: - Two deliveries at once

  /// Starts a delivery and returns once the pipeline has taken it as far as
  /// it goes: the read after it queues behind it on the pipeline's actor.
  func start(
    _ pipeline: NotePipeline, _ work: @escaping @Sendable (NotePipeline) async throws -> Void
  ) async throws -> Task<Void, any Error> {
    let task = Task.immediate { try await work(pipeline) }
    _ = try await pipeline.nextRetryDate()
    return task
  }

  @Test(arguments: [true, false])
  func aTapDuringTheAutomaticDeliverySendsNothingTwice(takesToDos: Bool) async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: takesToDos)
    reminders.hold(at: gate)
    let pipeline = pipeline(engine(), destinations: [reminders])
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.recording.noteID

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    let tap = try await start(pipeline) { try await $0.deliver(noteID: noteID, to: .reminders) }
    await gate.release()
    try await run
    try await tap.value

    #expect(reminders.deliveries.count == 1)
    #expect(watch.results.map(\.outcome) == [.delivered])
    let records = try storedNote(noteID)?.deliveries
    #expect(records == [DeliveryRecord(destination: .reminders, succeeded: true)])
  }

  @Test func aTapDuringAnAutomaticDeliveryThatFailsTriesAgain() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true, status: .failed)
    reminders.hold(at: gate)
    let pipeline = pipeline(engine(), destinations: [reminders])
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.recording.noteID

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    let tap = try await start(pipeline) { try await $0.deliver(noteID: noteID, to: .reminders) }
    await gate.release()
    try await run
    try await tap.value

    #expect(reminders.deliveries.count == 2)
    #expect(watch.results.map(\.outcome) == [.failed])
    #expect(try storedNote(noteID)?.orderedItems.contains(where: \.isInReminders) == false)
  }

  /// A claim lives only as long as the app: a relaunch can deliver.
  @Test func anAppThatDiedWhileDeliveringCanDeliverAfterARelaunch() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true, isEnabled: false)
    let pipeline = pipeline(engine(), destinations: [reminders])
    let noteID = try await readyNote(through: pipeline)
    reminders.hold(at: gate)
    async let lost: Void = pipeline.deliver(noteID: noteID, to: .reminders)
    await gate.reached()

    let after = ScriptedDestination("reminders", takesToDos: true, isEnabled: false)
    let relaunched = self.pipeline(engine(), destinations: [after])
    try await relaunched.deliver(noteID: noteID, to: .reminders)

    #expect(after.deliveries.count == 1)
    await gate.release()
    try? await lost
  }

  @Test func aDeliveryRecordedDuringTheAutomaticOnesIsKept() async throws {
    let slow = ScriptedDestination("slow")
    slow.hold(at: gate)
    let asked = ScriptedDestination("asked", isEnabled: false)
    let pipeline = pipeline(engine(), destinations: [slow, asked])
    let chunks = try Fixture.chunks(count: 1)
    let noteID = chunks[0].metadata.recording.noteID

    async let run: Void = pipeline.receive(chunks[0])
    await gate.reached()
    try await pipeline.deliver(noteID: noteID, to: asked.id)
    await gate.release()
    try await run

    let records = try #require(try storedNote(noteID)).deliveries
    #expect(
      Set(records) == [
        DeliveryRecord(destination: slow.id, succeeded: true),
        DeliveryRecord(destination: asked.id, succeeded: true),
      ])
  }

  /// The Note is made again while its first delivery is still under way.
  @Test func aNoteMadeAgainDuringItsDeliveryIsNotDeliveredTwice() async throws {
    let reminders = ScriptedDestination("reminders", takesToDos: true)
    reminders.hold(at: gate)
    let pipeline = pipeline(engine(), destinations: [reminders])
    let chunks = try Fixture.chunks(count: 3)
    let noteID = chunks[0].metadata.recording.noteID
    try await receiveAllButTheMiddle(of: chunks, through: pipeline)

    async let run: Void = pipeline.finishStalledRecordings()
    await gate.reached()
    async let late: Void = pipeline.receive(chunks[1])
    // Until the second making has notified, then on to its deliveries.
    while notifier.posted.count < 2 { await Task.yield() }
    for _ in 0..<20 { _ = try await pipeline.nextRetryDate() }
    await gate.release()
    try await run
    try await late

    try expectWhole(noteID)
    #expect(reminders.deliveries.count == 1)
  }
}
