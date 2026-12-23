import DestinationKit
import EngineKit
import Foundation
import NoteKit
import OSLog
import SwiftData
import Testing
import TransferKit

@testable import PipelineKit

/// Logs carry IDs, durations and usage only: no transcript, audio or Note content.
@Suite struct LogPrivacyTests {
  static let transcript = "ZEBRAQUILL transcript sentence about the quarterly budget"
  static let itemText = "Send OKAPIMARBLE the revised deck by Friday."
  static let wristText = "PELICANSTRIPE deck"
  static let title = "NARWHALCOMET deck for Lan"
  static let oneLiner = "GIRAFFEPEBBLE one-liner."

  static let secrets = [transcript, itemText, wristText, title, oneLiner].flatMap {
    $0.split(separator: " ").map(String.init).filter { $0.count > 8 }
  }

  /// Everything the process logged under WristNote's subsystem since `start`.
  static func messages(since start: Date) throws -> [String] {
    let store = try OSLogStore(scope: .currentProcessIdentifier)
    return try store.getEntries(at: store.position(date: start))
      .compactMap { $0 as? OSLogEntryLog }
      .filter { $0.subsystem == Logger.wristNoteSubsystem }
      .map(\.composedMessage)
  }

  func draft() -> NoteDraft {
    NoteDraft(
      title: Self.title,
      oneLiner: Self.oneLiner,
      mode: .memo,
      items: [
        DraftItem(
          kind: .commitment, text: Self.itemText, wristText: Self.wristText, owner: .me,
          due: nil, confidence: 0.9,
          evidence: Evidence(segmentIDs: [0], timestampMilliseconds: 0), quote: Self.itemText)
      ],
      segments: [Fixture.segment(0, Self.transcript)]
    )
  }

  func run(engine: any Engine?) async throws -> UUID {
    let directory = try Fixture.directory()
    let pipeline = NotePipeline(
      modelContainer: try Fixture.container(),
      inbox: ChunkInbox(directory: directory.appending(path: "chunks")),
      audioDirectory: directory.appending(path: "audio"),
      engine: orNeedsKey { engine },
      destinations: [ScriptedDestination("files")],
      retention: { .deleteAfterProcessing }
    )
    let chunks = try Fixture.chunks(count: 2)
    for chunk in chunks { try await pipeline.receive(chunk) }
    try await pipeline.enforceRetention()
    try await pipeline.delete(noteID: chunks[0].metadata.recording.noteID)
    return chunks[0].metadata.recording.noteID
  }

  @Test func theLogsOfAWholeRecordingNeverHoldNoteContent() async throws {
    let start = Date.now.addingTimeInterval(-1)
    let noteID = try await run(engine: ScriptedEngine(draft: draft()))

    let messages = try Self.messages(since: start)
    #expect(
      messages.contains { $0.contains(noteID.uuidString) },
      "the pipeline logged nothing, so this test would pass for the wrong reason")
    for message in messages {
      for secret in Self.secrets {
        #expect(!message.contains(secret), "a log line carries Note content: \(secret)")
      }
    }
  }

  @Test func theLogsOfAFailedRunNeverHoldNoteContent() async throws {
    let start = Date.now.addingTimeInterval(-1)
    let noteID = try await run(engine: ScriptedEngine(.failure))

    let messages = try Self.messages(since: start)
    #expect(messages.contains { $0.contains(noteID.uuidString) })
    for message in messages {
      for secret in Self.secrets {
        #expect(!message.contains(secret))
      }
    }
  }
}
