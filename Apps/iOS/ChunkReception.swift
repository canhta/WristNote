import DestinationKit
import EngineKit
import Foundation
import NoteKit
import PipelineKit
import SwiftData
import TransferKit
import os

/// Feeds Chunks arriving from the Watch into the pipeline, and the Watch's
/// deletions too. Kept alive by the app, because WCSession holds its delegate
/// weakly.
final class ChunkReception: Sendable {
  fileprivate let pipeline: NotePipeline
  private let link: PhoneChunkLink
  private static let logger = Logger(subsystem: "com.canhta.wristnote", category: "ChunkReception")

  init(modelContainer: ModelContainer, setup: OpenAISetup) throws {
    let inbox = ChunkInbox(directory: try PhoneStorage.chunks())
    let pipeline = NotePipeline(
      modelContainer: modelContainer,
      inbox: inbox,
      audioDirectory: try PhoneStorage.audio(),
      engine: { try setup.engine() },
      destinations: [WatchDestination()],
      retention: { AudioRetention.stored() },
      audioRemoved: { PhoneChunkLink.sendEvidenceExpiry(noteID: $0) }
    )
    self.pipeline = pipeline
    link = PhoneChunkLink(
      inbox: inbox,
      received: { chunk in
        Task {
          do {
            try await pipeline.receive(chunk)
          } catch {
            Self.logger.error(
              "Pipeline failed for note \(chunk.metadata.noteID, privacy: .public): \(error)")
          }
        }
      },
      deletionRequested: { noteID in
        Task {
          do {
            try await pipeline.delete(noteID: noteID)
          } catch {
            Self.logger.error("Deleting note \(noteID, privacy: .public) failed: \(error)")
          }
        }
      }
    )
  }

  /// Activates the session, picks up Chunks stored before a relaunch and
  /// processes Notes that waited for an Engine.
  func start() {
    link.activate()
    Task { [pipeline] in
      do {
        try await pipeline.resumeStoredRecordings()
        try await pipeline.processQueuedNotes()
        try await pipeline.enforceRetention()
      } catch {
        Self.logger.error("Resuming stored Recordings failed: \(error)")
      }
    }
  }

  /// Processes the Notes that waited for the Wearer to set up an Engine.
  func engineBecameReady() async {
    do {
      try await pipeline.processQueuedNotes()
    } catch {
      Self.logger.error("Processing queued Notes failed: \(error)")
    }
  }
}

extension ChunkReception {
  /// Deletes audio whose retention period is over, such as after the Wearer
  /// shortens it or a day passes while the app stays open.
  func enforceRetention() async {
    do {
      try await pipeline.enforceRetention()
    } catch {
      Self.logger.error("Enforcing audio retention failed: \(error)")
    }
  }
}
