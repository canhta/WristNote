import AVFoundation
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// An Engine that listens to the Segments it is given and cites, as the
/// Evidence of one Item, the first moment speech starts again after a pause
/// inside a Segment (past the padding at its start): a moment it found on its
/// own timeline.
actor ListeningEngine: Engine {
  func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  func answer(_ input: QuestionInput) async throws -> AnswerResult {
    throw EngineError.refused
  }

  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult {
    throw EngineError.refused
  }

  func makeNote(from input: EngineInput) async throws -> EngineResult {
    var cited: (segment: Int, milliseconds: Int)?
    for segment in input.segments where cited == nil {
      if let onset = try SegmenterTests.onsets(in: segment.audio).first(where: { $0 > 1_000 }) {
        cited = (segment.id, segment.startMilliseconds + onset)
      }
    }
    let segments = input.segments.map {
      Segment(
        id: $0.id, startMilliseconds: $0.startMilliseconds,
        durationMilliseconds: $0.durationMilliseconds, text: "Words.")
    }
    let items = cited.map { cited in
      [
        DraftItem(
          kind: .commitment, text: "I will send the deck.", wristText: "Send the deck",
          owner: .me, due: nil, confidence: 0.9,
          evidence: Evidence(
            segmentIDs: [cited.segment], timestampMilliseconds: cited.milliseconds),
          quote: "Words."
        )
      ]
    }
    return EngineResult(
      draft: NoteDraft(
        title: "Deck", oneLiner: "One line.", mode: .meeting, items: items ?? [],
        segments: segments),
      usage: Usage(audioSeconds: 0, tokensByModel: [:]))
  }
}

@Suite struct EvidenceReplayTests {
  let container: ModelContainer
  let directory: URL

  init() throws {
    container = try Fixture.container()
    directory = try Fixture.directory()
  }

  /// 90 s: 6 s of leading silence and a 6 s pause, both removed before the
  /// Engine hears them, then a 0.6 s pause that stays. Speech starts again
  /// at 69.6 s of the original audio: the cited moment.
  static let citedMilliseconds = 69_600
  static func speech(_ ms: Int) -> Bool {
    (6_000..<30_000).contains(ms) || (36_000..<69_000).contains(ms) || ms >= citedMilliseconds
  }

  @Test(.timeLimit(.minutes(1)))
  @MainActor func evidenceReplayLandsWithinTwoSecondsOfTheCitedMoment() async throws {
    let chunks = try Fixture.speechChunks(milliseconds: 90_000, speech: Self.speech)
    let audioDirectory = directory.appending(path: "audio")
    let destination = ScriptedDestination("files")
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: audioDirectory,
      engine: { ListeningEngine() },
      destinations: [destination]
    )
    for chunk in chunks { try await pipeline.receive(chunk) }

    let noteID = chunks[0].metadata.recording.noteID
    let note = try #require(
      try container.mainContext.fetch(
        FetchDescriptor<Note>(predicate: #Predicate { $0.id == noteID })
      ).first)
    let recording = try #require(note.recording)
    let item = try #require(note.orderedItems.first)
    let replay = try #require(
      EvidenceReplay(
        evidence: item.evidence, segments: note.segments,
        recordingMilliseconds: recording.durationMilliseconds))

    // Playback on the iPhone starts within 2 s of the cited moment...
    #expect(
      abs(replay.startMilliseconds - Self.citedMilliseconds) <= 2_000,
      "\(replay) for \(item.evidence)")
    #expect(replay.startMilliseconds <= Self.citedMilliseconds)

    // ...and the clip the Watch plays has the cited moment within its first 2 s.
    let clip = directory.appending(path: "clip.m4a")
    try replay.writeClip(from: audioDirectory.appending(path: recording.audioFileName), to: clip)
    let onsets = try SegmenterTests.onsets(in: clip)
    let cited = Self.citedMilliseconds - replay.startMilliseconds
    #expect(onsets.contains { abs($0 - cited) <= 50 }, "onsets \(onsets), cited at \(cited) ms")
    #expect(cited <= 2_000)
    let file = try AVAudioFile(forReading: clip)
    let clipMilliseconds = Int(Double(file.length) / file.processingFormat.sampleRate * 1000)
    #expect(abs(clipMilliseconds - replay.durationMilliseconds) <= 40)

    // Destinations get the same replay and the Recording audio it plays from.
    let delivery = try #require(destination.deliveries.first)
    let evidence = try #require(delivery.evidence)
    #expect(evidence.audio == audioDirectory.appending(path: recording.audioFileName))
    #expect(evidence.replays == [0: replay])
  }

  // MARK: - The replay window

  static let segments = [
    Segment(id: 0, startMilliseconds: 0, durationMilliseconds: 30_000, text: "a"),
    Segment(id: 1, startMilliseconds: 40_000, durationMilliseconds: 50_000, text: "b"),
  ]

  @Test func replayStartsALittleBeforeTheMomentAndRunsToTheEndOfItsSegment() throws {
    let replay = try #require(
      EvidenceReplay(
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 20_000),
        segments: Self.segments, recordingMilliseconds: 90_000))

    #expect(replay.startMilliseconds == 19_000)
    #expect(replay.durationMilliseconds == 11_000)
  }

  @Test func replayIsAtMostTwentySeconds() throws {
    let replay = try #require(
      EvidenceReplay(
        evidence: Evidence(segmentIDs: [1], timestampMilliseconds: 41_000),
        segments: Self.segments, recordingMilliseconds: 90_000))

    #expect(replay.startMilliseconds == 40_000)
    #expect(replay.durationMilliseconds == 20_000)
  }

  @Test func replayNearTheEndOfASegmentStillLastsFiveSecondsWithinTheRecording() throws {
    let nearSegmentEnd = try #require(
      EvidenceReplay(
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 29_500),
        segments: Self.segments, recordingMilliseconds: 90_000))
    #expect(nearSegmentEnd.startMilliseconds == 28_500)
    #expect(nearSegmentEnd.durationMilliseconds == 6_000)

    let nearRecordingEnd = try #require(
      EvidenceReplay(
        evidence: Evidence(segmentIDs: [1], timestampMilliseconds: 89_000),
        segments: Self.segments, recordingMilliseconds: 90_000))
    #expect(nearRecordingEnd.startMilliseconds == 88_000)
    #expect(nearRecordingEnd.durationMilliseconds == 2_000)
  }

  @Test func evidenceAtTheStartOfTheRecordingReplaysFromTheStart() throws {
    let replay = try #require(
      EvidenceReplay(
        evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 300),
        segments: Self.segments, recordingMilliseconds: 90_000))
    #expect(replay.startMilliseconds == 0)
  }

  @Test func evidenceOutsideTheRecordingHasNoReplay() {
    #expect(
      EvidenceReplay(
        evidence: Evidence(segmentIDs: [1], timestampMilliseconds: 95_000),
        segments: Self.segments, recordingMilliseconds: 90_000) == nil)
  }
}
