import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// A Note is dated by when its Recording started on the Watch, not by when
/// its Chunks reached the iPhone (issue #38).
@Suite struct RecordedTimeTests {
  let container: ModelContainer
  let directory: URL
  let utc = TimeZone(identifier: "UTC") ?? .gmt

  /// Monday 2026-12-14 23:50 UTC.
  let startedAt = Date(timeIntervalSince1970: 1_797_292_200)
  /// The iPhone was out of range: the Chunks arrive at 02:00 the next day.
  var arrivedAt: Date { startedAt.addingTimeInterval(2 * 3_600 + 10 * 60) }

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    ).first
  }

  @Test @MainActor func aNoteIsDatedByItsRecordingStartNotByWhenItsChunksArrived() async throws {
    let engine = ScriptedEngine(
      draft: Fixture.draft(items: [
        Fixture.item(.commitment, "Send the deck tomorrow.", due: .daysAfterRecording(1))
      ]))
    let watch = FakeWatch()
    let arrivedAt = arrivedAt
    let utc = utc
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: [],
      now: { arrivedAt },
      timeZone: { utc },
      watch: watch
    )
    let chunks = try Fixture.chunks(count: 2, mode: .memo, startedAt: startedAt)
    let noteID = chunks[0].metadata.recording.noteID

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.recordedAt == startedAt)
    #expect(await engine.inputs.first?.recordedAt == startedAt)
    // "Tomorrow" said on Monday night is Tuesday, though the Note arrived on Tuesday.
    #expect(note.orderedItems.first?.due == (try day(2026, 12, 15)))
    #expect(watch.notes.first?.recordedAt == startedAt)
    #expect(!watch.reports.isEmpty)
    #expect(watch.reports.allSatisfy { $0.recordedAt == startedAt })
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    #expect(
      NoteTimeline.days(of: [note], calendar: calendar).first?.start == (try day(2026, 12, 14)))
  }
}
