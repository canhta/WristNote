import DestinationKit
import EngineKit
import Foundation
import PipelineKit
import SwiftData
import TransferKit
import os

/// Feeds Chunks arriving from the Watch into the pipeline, and the Watch's
/// deletions too. Kept alive by the app, because WCSession holds its delegate
/// weakly.
final class ChunkReception: Sendable {
  private let pipeline: NotePipeline
  private let link: PhoneChunkLink
  private static let logger = Logger(subsystem: "com.canhta.wristnote", category: "ChunkReception")

  init(
    modelContainer: ModelContainer, setup: OpenAISetup, reminders: RemindersDestination
  ) throws {
    let inbox = ChunkInbox(directory: try PhoneStorage.chunks())
    let pipeline = NotePipeline(
      modelContainer: modelContainer,
      inbox: inbox,
      audioDirectory: try PhoneStorage.audio(),
      engine: { try setup.engine() },
      destinations: [WatchDestination(), reminders]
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
      },
      deliveryRequested: { request in
        Task {
          do {
            try await pipeline.deliver(
              noteID: request.noteID, to: DestinationID(request.destination))
          } catch {
            Self.logger.error(
              "Delivering note \(request.noteID, privacy: .public) failed: \(error)")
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
