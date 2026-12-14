import Foundation
import PipelineKit
import SwiftData
import TransferKit
import os

/// Feeds Chunks arriving from the Watch into the pipeline. Kept alive by the
/// app, because WCSession holds its delegate weakly.
final class ChunkReception: Sendable {
  private let pipeline: NotePipeline
  private let link: PhoneChunkLink

  init(modelContainer: ModelContainer) throws {
    let inbox = ChunkInbox(directory: try PhoneStorage.chunks())
    let pipeline = NotePipeline(
      modelContainer: modelContainer,
      inbox: inbox,
      audioDirectory: try PhoneStorage.audio(),
      engine: EngineNotConfigured(),
      destinations: []
    )
    self.pipeline = pipeline
    link = PhoneChunkLink(inbox: inbox) { chunk in
      Task {
        do {
          try await pipeline.receive(chunk)
        } catch {
          Logger(subsystem: "com.canhta.wristnote", category: "ChunkReception").error(
            "Pipeline failed for note \(chunk.metadata.noteID, privacy: .public): \(error)")
        }
      }
    }
  }

  /// Activates the session and picks up Chunks stored before a relaunch.
  func start() {
    link.activate()
    Task { [pipeline] in
      do {
        try await pipeline.resumeStoredRecordings()
      } catch {
        Logger(subsystem: "com.canhta.wristnote", category: "ChunkReception").error(
          "Resuming stored Recordings failed: \(error)")
      }
    }
  }
}
