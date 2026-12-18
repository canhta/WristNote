import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// An Engine that transcribes each Segment as "Segment <id>" and drafts one
/// key point per Segment, 500 ms into it on the Engine's timeline.
actor EchoEngine: Engine {
  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  private(set) var inputs: [EngineInput] = []

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    throw EngineError.refused
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    inputs.append(input)
    let segments = input.segments.map {
      Segment(
        id: $0.id,
        startMilliseconds: $0.startMilliseconds,
        durationMilliseconds: $0.durationMilliseconds,
        text: "Segment \($0.id)"
      )
    }
    let items = segments.map { segment in
      DraftItem(
        kind: .keyPoint,
        text: "Point from segment \(segment.id).",
        wristText: "Point \(segment.id)",
        owner: .others,
        due: nil,
        confidence: 0.8,
        evidence: Evidence(
          segmentIDs: [segment.id], timestampMilliseconds: segment.startMilliseconds + 500),
        quote: "Point from segment"
      )
    }
    return EngineResult(
      draft: NoteDraft(
        title: "Long meeting", oneLiner: "One line.", mode: .meeting, items: items,
        segments: segments),
      usage: Usage(audioSeconds: 0, tokensByModel: [:])
    )
  }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    throw EngineError.refused
  }
}

@Suite struct SegmentedRecordingTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  @MainActor func storedNote(_ noteID: UUID) throws -> Note? {
    try container.mainContext.fetch(
      FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
    )
    .first
  }

  /// Every minute: 25 s of speech, a 0.6 s pause, 26.4 s of speech, 4 s of
  /// silence, 4 s of speech. Each 4 s silence is removed, so the Engine hears
  /// 31 Segments: one per minute and the last 4 s.
  static func meetingSpeech(_ ms: Int) -> Bool {
    let second = ms % 60_000
    return !(25_000..<25_600).contains(second) && !(52_000..<56_000).contains(second)
  }

  @Test(.timeLimit(.minutes(2)))
  @MainActor func aThirtyMinuteRecordingBecomesSegmentsMappedBackToTheOriginalAudio()
    async throws
  {
    let thirtyMinutes = 30 * 60_000
    let chunks = try Fixture.speechChunks(milliseconds: thirtyMinutes, speech: Self.meetingSpeech)
    let noteID = chunks[0].metadata.recording.noteID
    let engine = EchoEngine()
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine },
      destinations: []
    )

    for chunk in chunks { try await pipeline.receive(chunk) }

    let note = try #require(try storedNote(noteID))
    #expect(note.status == .ready)
    #expect(abs((note.recording?.durationMilliseconds ?? 0) - thirtyMinutes) <= 100)

    // The Engine heard Segments of at most 60 s, with every 4 s silence gone.
    let input = try #require(await engine.inputs.first)
    #expect(input.segments.count == 31)
    #expect(input.segments.allSatisfy { $0.durationMilliseconds <= 60_000 })
    let padding = Segmenter().paddingMilliseconds
    let heard = input.segments.map(\.durationMilliseconds).reduce(0, +)
    #expect(abs(heard - (thirtyMinutes - 30 * (4_000 - 2 * padding))) <= 1_000)
    // Segment audio is working material, gone once the Engine is done.
    #expect(
      !input.segments.contains {
        FileManager.default.fileExists(atPath: $0.audio.path(percentEncoded: false))
      })

    // The stored Note keeps each Segment's text at its place in the Recording.
    let segments = note.segments.sorted { $0.id < $1.id }
    #expect(segments.map(\.text) == (0..<31).map { "Segment \($0)" })
    #expect(segments.first?.startMilliseconds == 0)
    for (minute, segment) in segments.enumerated().dropFirst() {
      let expected = (minute - 1) * 60_000 + 56_000 - padding
      #expect(
        abs(segment.startMilliseconds - expected) <= 40,
        "segment \(segment.id) starts at \(segment.startMilliseconds) ms")
    }
    // Evidence timestamps are mapped through the offset map too.
    let starts = Dictionary(uniqueKeysWithValues: segments.map { ($0.id, $0.startMilliseconds) })
    #expect(note.orderedItems.count == 31)
    for item in note.orderedItems {
      let segmentID = try #require(item.content.evidence.segmentIDs.first)
      #expect(item.content.evidence.timestampMilliseconds == (starts[segmentID] ?? 0) + 500)
    }
  }
}
