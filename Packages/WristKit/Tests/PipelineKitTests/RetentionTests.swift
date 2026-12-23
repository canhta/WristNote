import DestinationKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import EngineKit
@testable import PipelineKit

/// Audio retention is enforced on the iPhone, against a clock the test moves.
@Suite struct RetentionTests {
  static let start = Date(timeIntervalSince1970: 1_800_000_000)
  static let day: TimeInterval = 24 * 60 * 60

  let container: ModelContainer
  let directory: URL
  let clock = Changeable(RetentionTests.start)
  let retention: Changeable<AudioRetention>
  let removedAudio = Changeable<[UUID]>([])
  let dataRemoved = Changeable<[UUID]>([])

  init(retention: AudioRetention = .sevenDays) throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
    self.retention = Changeable(retention)
  }

  var inboxDirectory: URL { directory.appending(path: "chunks") }
  var audioDirectory: URL { directory.appending(path: "audio") }

  func pipeline(_ engine: (any Engine)?) -> NotePipeline {
    let clock = clock
    let retention = retention
    let removedAudio = removedAudio
    let dataRemoved = dataRemoved
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: inboxDirectory),
      audioDirectory: audioDirectory,
      engine: orNeedsKey { engine },
      destinations: [],
      retention: { retention.current },
      now: { clock.current },
      audioRemoved: { removedAudio.current.append($0) },
      noteDataRemoved: { dataRemoved.current.append($0) }
    )
  }

  func record(_ pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 2)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  func audioFile(_ noteID: UUID) -> URL {
    audioDirectory.appending(path: "\(noteID.uuidString).m4a")
  }

  func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  func chunkFolder(_ noteID: UUID) -> URL {
    inboxDirectory.appending(path: noteID.uuidString)
  }

  @MainActor func note(_ noteID: UUID) throws -> Note {
    try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
  }

  func readyEngine() -> ScriptedEngine {
    ScriptedEngine(draft: Fixture.draft(items: [Fixture.item(.commitment, "Send the deck.")]))
  }

  @Test @MainActor func audioIsKeptWhileTheNoteIsMadeAndForSevenDaysByDefault() async throws {
    let pipeline = pipeline(readyEngine())
    let noteID = try await record(pipeline)

    let note = try note(noteID)
    #expect(note.status == .ready)
    #expect(note.processedAt == Self.start)
    #expect(note.recording?.hasAudio == true)
    #expect(exists(audioFile(noteID)))
    #expect(exists(chunkFolder(noteID)))
  }

  @Test @MainActor func sevenDayAudioIsDeletedOnTheSeventhDayWithItsChunks() async throws {
    let pipeline = pipeline(readyEngine())
    let noteID = try await record(pipeline)

    clock.current = Self.start.addingTimeInterval(7 * Self.day - 1)
    try await pipeline.enforceRetention()
    #expect(exists(audioFile(noteID)))
    #expect(exists(chunkFolder(noteID)))

    clock.current = Self.start.addingTimeInterval(7 * Self.day)
    try await pipeline.enforceRetention()
    let note = try note(noteID)
    #expect(!exists(audioFile(noteID)))
    #expect(!exists(chunkFolder(noteID)))
    #expect(note.recording?.hasAudio == false)
    #expect(note.status == .ready)
    #expect(note.orderedItems.map(\.text) == ["Send the deck."])
    // Told once, so the Watch can drop its Evidence clips.
    #expect(removedAudio.current == [noteID])
    try await pipeline.enforceRetention()
    #expect(removedAudio.current == [noteID])
  }

  @Test @MainActor func whatTheEngineKeptForANoteGoesWhenItsRetentionEnds() async throws {
    let pipeline = pipeline(readyEngine())
    let noteID = try await record(pipeline)

    clock.current = Self.start.addingTimeInterval(7 * Self.day - 1)
    try await pipeline.enforceRetention()
    #expect(dataRemoved.current.isEmpty)

    clock.current = Self.start.addingTimeInterval(7 * Self.day)
    try await pipeline.enforceRetention()
    #expect(dataRemoved.current == [noteID])
  }

  @Test @MainActor func deleteAfterProcessingRemovesAudioAsSoonAsTheNoteIsReady() async throws {
    let suite = try RetentionTests(retention: .deleteAfterProcessing)
    let pipeline = suite.pipeline(suite.readyEngine())
    let noteID = try await suite.record(pipeline)

    let note = try suite.note(noteID)
    #expect(note.status == .ready)
    #expect(!suite.exists(suite.audioFile(noteID)))
    #expect(!suite.exists(suite.chunkFolder(noteID)))
    #expect(note.recording?.hasAudio == false)
  }

  /// The transcriber may have been wrong, and the audio is then all there is.
  @Test @MainActor func aRecordingInWhichNothingWasHeardKeepsItsAudioUntilItIsDeleted()
    async throws
  {
    let suite = try RetentionTests(retention: .deleteAfterProcessing)
    let pipeline = suite.pipeline(
      ScriptedEngine(draft: Fixture.draft(segments: [Fixture.segment(0, " ")])))
    let noteID = try await suite.record(pipeline)
    #expect(try suite.note(noteID).heardNothing)

    suite.clock.current = Self.start.addingTimeInterval(1000 * Self.day)
    try await pipeline.enforceRetention()
    #expect(suite.exists(suite.audioFile(noteID)))
    #expect(try suite.note(noteID).recording?.hasAudio == true)

    try await pipeline.delete(noteID: noteID)
    #expect(!suite.exists(suite.audioFile(noteID)))
    #expect(!suite.exists(suite.chunkFolder(noteID)))
  }

  @Test @MainActor func keepNeverDeletesAudio() async throws {
    let suite = try RetentionTests(retention: .keep)
    let pipeline = suite.pipeline(suite.readyEngine())
    let noteID = try await suite.record(pipeline)

    suite.clock.current = Self.start.addingTimeInterval(1000 * Self.day)
    try await pipeline.enforceRetention()

    #expect(suite.exists(suite.audioFile(noteID)))
    #expect(try suite.note(noteID).recording?.hasAudio == true)
  }

  @Test @MainActor func aShorterChoiceAppliesToAudioKeptEarlier() async throws {
    let suite = try RetentionTests(retention: .keep)
    let pipeline = suite.pipeline(suite.readyEngine())
    let noteID = try await suite.record(pipeline)
    #expect(suite.exists(suite.audioFile(noteID)))

    suite.retention.current = .deleteAfterProcessing
    try await pipeline.enforceRetention()

    #expect(!suite.exists(suite.audioFile(noteID)))
    #expect(!suite.exists(suite.chunkFolder(noteID)))
  }

  @Test @MainActor func aFailedNoteKeepsItsAudioWhateverTheChoice() async throws {
    let suite = try RetentionTests(retention: .deleteAfterProcessing)
    let pipeline = suite.pipeline(ScriptedEngine(.failure))
    let noteID = try await suite.record(pipeline)

    suite.clock.current = Self.start.addingTimeInterval(30 * Self.day)
    try await pipeline.enforceRetention()

    #expect(try suite.note(noteID).status == .failed)
    #expect(suite.exists(suite.audioFile(noteID)))
    #expect(suite.exists(suite.chunkFolder(noteID)))
  }

  @Test @MainActor func aNoteWaitingForAnEngineKeepsItsAudio() async throws {
    let suite = try RetentionTests(retention: .deleteAfterProcessing)
    let pipeline = suite.pipeline(nil)
    let noteID = try await suite.record(pipeline)

    suite.clock.current = Self.start.addingTimeInterval(30 * Self.day)
    try await pipeline.enforceRetention()

    #expect(try suite.note(noteID).status == .queued)
    #expect(suite.exists(suite.audioFile(noteID)))
  }

  @Test @MainActor func aChunkResentAfterDeletionIsClearedByTheNextSweep() async throws {
    let suite = try RetentionTests(retention: .deleteAfterProcessing)
    let pipeline = suite.pipeline(suite.readyEngine())
    let chunks = try Fixture.chunks(count: 2)
    for chunk in chunks { try await pipeline.receive(chunk) }
    let noteID = chunks[0].metadata.recording.noteID
    #expect(!suite.exists(suite.chunkFolder(noteID)))

    try await pipeline.receive(chunks[0])
    #expect(suite.exists(suite.chunkFolder(noteID)))
    try await pipeline.enforceRetention()

    #expect(!suite.exists(suite.chunkFolder(noteID)))
    #expect(try suite.note(noteID).status == .ready)
  }

  @Test @MainActor func deletingANoteWhoseAudioWasRetainedAwayLeavesOtherAudioAlone() async throws {
    let pipeline = pipeline(readyEngine())
    let first = try await record(pipeline)
    clock.current = Self.start.addingTimeInterval(8 * Self.day)
    let second = try await record(pipeline)
    #expect(try note(first).recording?.hasAudio == false)

    try await pipeline.delete(noteID: first)

    #expect(exists(audioFile(second)))
    #expect(try note(second).recording?.hasAudio == true)
  }
}
