import DestinationKit
import EngineKit
import Foundation
import NoteKit
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// The voices in a Recording, from the finder to the Engine (ADR-0014).
@Suite struct SpeakerFinderTests {
  struct ScriptedFinder: SpeakerFinder {
    struct Failure: Error {}
    /// Nil fails.
    let found: [SpeakerTurn]?

    func turns(in audio: URL) async throws -> [SpeakerTurn] {
      guard let found else { throw Failure() }
      return found
    }
  }

  /// The Segments the Engine is given for a short Recording, and whether its
  /// Note was made.
  func make(with finder: ScriptedFinder) async throws -> (segments: [SegmentAudio], ready: Bool) {
    let container = try Fixture.container()
    let directory = try Fixture.directory()
    let engine = ScriptedEngine(draft: Fixture.draft(items: []))
    let pipeline = NotePipeline(
      modelContainer: container,
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: { engine }, speakers: finder, destinations: [])
    for chunk in try Fixture.chunks(count: 1) { try await pipeline.receive(chunk) }
    let notes = try ModelContext(container).fetch(FetchDescriptor<Note>())
    return (try #require(await engine.inputs.first).segments, notes.map(\.status) == [.ready])
  }

  @Test func theEngineIsToldWhoSpeaksWhen() async throws {
    let turns = [
      SpeakerTurn(startMilliseconds: 0, endMilliseconds: 100, speaker: 0),
      SpeakerTurn(startMilliseconds: 100, endMilliseconds: 150, speaker: 1),
    ]
    let made = try await make(with: ScriptedFinder(found: turns))
    #expect(made.segments.flatMap(\.turns) == turns)
    #expect(made.ready)
  }

  @Test func aNoteIsStillMadeWhenTheVoicesCannotBeToldApart() async throws {
    let made = try await make(with: ScriptedFinder(found: nil))
    #expect(made.segments.flatMap(\.turns).isEmpty)
    #expect(made.ready)
  }
}
