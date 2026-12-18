import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit
import WristKitTestSupport

@testable import PipelineKit

/// What the pipeline records about spend, and how it protects what it stores.
@Suite struct UsageAndProtectionTests {
  static let model = "gpt-5.4-mini"

  let container: ModelContainer
  let directory: URL
  let clock: Changeable<Date>

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
    clock = Changeable(Self.date(2026, 11, 29))
  }

  static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
      ?? .distantPast
  }

  func pipeline(_ engine: any Engine) -> NotePipeline {
    let clock = clock
    return NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [],
      retention: { .keep },
      now: { clock.current }
    )
  }

  func record(_ pipeline: NotePipeline) async throws -> UUID {
    let chunks = try Fixture.chunks(count: 2)
    for chunk in chunks { try await pipeline.receive(chunk) }
    return chunks[0].metadata.recording.noteID
  }

  func engine(seconds: Double, input: Int, output: Int) -> ScriptedEngine {
    ScriptedEngine(
      .result(
        EngineResult(
          draft: Fixture.draft(),
          usage: Usage(
            audioSeconds: seconds,
            tokensByModel: [Self.model: TokenUsage(input: input, cachedInput: 0, output: output)]
          ))))
  }

  @Test @MainActor func eachNoteStoresWhatItsEngineRunConsumed() async throws {
    let pipeline = pipeline(engine(seconds: 42, input: 900, output: 80))
    let noteID = try await record(pipeline)

    let note = try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
    #expect(
      note.usage
        == Usage(
          audioSeconds: 42,
          tokensByModel: [Self.model: TokenUsage(input: 900, cachedInput: 0, output: 80)]))
  }

  @Test @MainActor func theMeterAccumulatesPerCalendarMonthAcrossRecordings() async throws {
    let pipeline = pipeline(engine(seconds: 60, input: 1000, output: 100))
    clock.current = Self.date(2026, 11, 29)
    _ = try await record(pipeline)
    clock.current = Self.date(2026, 12, 3)
    _ = try await record(pipeline)
    clock.current = Self.date(2026, 12, 20)
    _ = try await record(pipeline)

    let notes = try container.mainContext.fetch(FetchDescriptor<Note>())
    let december = UsageMeter.usage(
      of: notes, questions: [], inMonthOf: Self.date(2026, 12, 14), calendar: Self.calendar)
    let november = UsageMeter.usage(
      of: notes, questions: [], inMonthOf: Self.date(2026, 11, 14), calendar: Self.calendar)

    #expect(december.audioMinutes == 2)
    #expect(
      december.tokensByModel == [Self.model: TokenUsage(input: 2000, cachedInput: 0, output: 200)])
    #expect(november.audioMinutes == 1)
  }

  @Test @MainActor func aFailedRunAddsNothingToTheMeter() async throws {
    let pipeline = pipeline(ScriptedEngine(.failure))
    _ = try await record(pipeline)

    let notes = try container.mainContext.fetch(FetchDescriptor<Note>())
    #expect(
      UsageMeter.usage(of: notes, questions: [], inMonthOf: clock.current, calendar: Self.calendar)
        == .none)
  }

  /// Starts a folder in a class other than the Notes' class, which the Mac
  /// gives new files by default, so the test sees the pipeline change it.
  /// Hosts differ in which classes a folder takes: the GitHub macOS runner
  /// answers EINVAL for `completeUnlessOpen`. A host that takes neither
  /// other class leaves the folder in its default class; the reads that
  /// follow still check every file the pipeline wrote.
  static func startInAnotherClass(_ folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for other in [FileProtectionType.complete, .completeUnlessOpen] {
      do {
        try FileManager.default.setAttributes(
          [.protectionKey: other], ofItemAtPath: folder.path(percentEncoded: false))
        return
      } catch {
        continue
      }
    }
  }

  @Test func receivedChunksAndReassembledAudioAreFileProtected() async throws {
    let chunksRoot = directory.appending(path: "chunks")
    let audioDirectory = directory.appending(path: "audio")
    for existing in [chunksRoot, audioDirectory] { try Self.startInAnotherClass(existing) }
    let chunks = try Fixture.chunks(count: 2)
    let noteID = chunks[0].metadata.recording.noteID
    let pipeline = pipeline(engine(seconds: 1, input: 1, output: 1))
    for chunk in chunks { try await pipeline.receive(chunk) }

    let chunkFolder = chunksRoot.appending(path: noteID.uuidString)
    let paths = [
      chunksRoot, chunkFolder, chunkFolder.appending(path: "0.m4a"),
      chunkFolder.appending(path: "0.json"), audioDirectory,
      audioDirectory.appending(path: "\(noteID.uuidString).m4a"),
    ]
    for path in paths {
      let protection =
        try FileManager.default.attributesOfItem(
          atPath: path.path(percentEncoded: false))[.protectionKey] as? FileProtectionType
      #expect(protection == StoragePolicy.fileProtection, "\(path.lastPathComponent)")
    }
  }
}
