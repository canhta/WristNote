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
  fileprivate let queuedRetry: QueuedNoteRetry
  private static let logger = Logger(category: "ChunkReception")

  /// - Parameters:
  ///   - sessionReady: Called whenever the session can reach a Watch app.
  init(
    modelContainer: ModelContainer,
    selection: EngineSelection,
    reminders: RemindersDestination,
    calendar: CalendarSetup,
    uploads: BackgroundUploadTransport?,
    sessionReady: @escaping @Sendable () -> Void
  ) throws {
    let inbox = ChunkInbox(directory: try PhoneStorage.chunks())
    let pipeline = NotePipeline(
      modelContainer: modelContainer,
      inbox: inbox,
      audioDirectory: try PhoneStorage.audio(),
      engine: {
        #if DEBUG
          if RefusingEngine.isAsked { return RefusingEngine() }
        #endif
        return try selection.engine()
      },
      destinations: [reminders],
      retention: { AudioRetention.stored() },
      profile: { Profile.stored() },
      rules: { Rule.stored() },
      templates: { TemplateSettings.stored() },
      calendar: { calendar.activeSource },
      audioRemoved: { PhoneChunkLink.sendEvidenceExpiry(noteID: $0) },
      watch: SessionWatchDelivery(),
      notifier: UserNotificationNotifier(),
      showsNoteText: { NotificationSettings().showsNoteText },
      noteDataRemoved: { try uploads?.remove(noteID: $0) }
    )
    self.pipeline = pipeline
    let queuedRetry = QueuedNoteRetry(pipeline: pipeline)
    self.queuedRetry = queuedRetry
    let answerer = QuestionAnswerer(
      modelContainer: modelContainer,
      audioDirectory: try PhoneStorage.audio(),
      engine: { try selection.engine() }
    )
    link = PhoneChunkLink(
      inbox: inbox,
      received: { chunk in
        Task {
          do {
            try await pipeline.receive(chunk)
          } catch {
            Self.logger.error(
              "Pipeline failed for note \(chunk.metadata.recording.noteID, privacy: .public): \(error)"
            )
          }
          await queuedRetry.schedule()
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
      retryRequested: { noteID in
        Task {
          do {
            try await pipeline.retry(noteID: noteID)
          } catch {
            Self.logger.error("Retrying note \(noteID, privacy: .public) failed: \(error)")
          }
        }
      },
      deliveryRequested: { request in
        Task {
          do {
            try await pipeline.deliver(
              noteID: request.noteID, to: request.destination)
          } catch {
            Self.logger.error(
              "Delivering note \(request.noteID, privacy: .public) failed: \(error)")
          }
        }
      },
      questionAsked: { question in
        Task {
          let result = await answerer.answer(question)
          await WatchAnswers().send(result.reply, clips: result.clipFiles)
        }
      },
      sessionReady: sessionReady
    )
  }

  /// Activates the session, picks up Chunks stored before a relaunch,
  /// finishes Recordings that stopped arriving and processes Notes that
  /// waited for an Engine or for their retry time, then keeps doing so while
  /// the app runs, and as soon as the network returns.
  func start() {
    link.activate()
    queuedRetry.start()
    Task { [pipeline] in
      do {
        try await pipeline.resumeStoredRecordings()
        try await pipeline.finishStalledRecordings()
        try await pipeline.processQueuedNotes()
        try await pipeline.enforceRetention()
      } catch {
        Self.logger.error("Resuming stored Recordings failed: \(error)")
      }
      await Self.retryWhenDue(pipeline)
    }
  }

  /// Sleeps until the next queued Note is due, then processes it, and at
  /// least once a minute finishes Recordings that stopped arriving. A Note
  /// queued for a busy service gets its next attempt here; one queued for a
  /// network failure gets it as soon as the network returns, or from a
  /// background task while the app is not running (`QueuedNoteRetry`).
  private static func retryWhenDue(_ pipeline: NotePipeline) async {
    while !Task.isCancelled {
      do {
        let next = try await pipeline.nextRetryDate()
        let wait = next.map { max($0.timeIntervalSinceNow, 1) } ?? 60
        try await Task.sleep(for: .seconds(min(wait, 60)))
        try await pipeline.finishStalledRecordings()
        if let next, next <= .now { try await pipeline.processQueuedNotes() }
      } catch {
        logger.error("Retrying queued Notes failed: \(error)")
        try? await Task.sleep(for: .seconds(60))
      }
    }
  }

  /// Reprocesses a failed Note from its stored audio.
  func retry(noteID: UUID) async {
    do {
      try await pipeline.retry(noteID: noteID)
    } catch {
      Self.logger.error("Retrying note \(noteID, privacy: .public) failed: \(error)")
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

extension ChunkReception {
  /// Delivers a ready Note to a Destination because the Wearer pressed its
  /// button, such as Add to Reminders, on the Note's notification; a failure
  /// is notified, since no screen shows it.
  func deliver(noteID: UUID, to destination: DestinationID) async {
    do {
      try await pipeline.deliver(noteID: noteID, to: destination, notifyingFailure: true)
    } catch {
      Self.logger.error(
        "Delivering note \(noteID, privacy: .public) to \(destination.rawValue, privacy: .public) failed: \(error)"
      )
    }
  }
}

extension ChunkReception {
  /// What the iPhone Note asks of the pipeline for its to-dos (#112).
  var toDoActions: ToDoActions {
    ToDoActions(
      markDone: { [pipeline] noteID, position, isDone in
        do {
          try await pipeline.markDone(isDone, item: position, ofNote: noteID)
        } catch {
          Self.logger.error("Ticking an Item of note \(noteID, privacy: .public) failed: \(error)")
        }
      },
      addToReminders: { [pipeline] noteID, toDos in
        do {
          return try await pipeline.deliver(toDos, ofNote: noteID, to: .reminders)
        } catch {
          Self.logger.error(
            "Adding note \(noteID, privacy: .public) to Reminders failed: \(error)")
          return .failed
        }
      })
  }
}

extension ChunkReception {
  /// What the Templates screens ask of the pipeline.
  var templateActions: TemplateActions {
    TemplateActions(
      preview: { [pipeline] noteID, template in
        try await pipeline.preview(noteID: noteID, template: template)
      },
      rewrite: { [pipeline] noteID, rewrite in
        try await pipeline.rewrite(noteID: noteID, with: rewrite)
      })
  }
}

extension ChunkReception {
  /// Fixes a misheard word in a Note's transcript and learns the right one.
  func correctWord(noteID: UUID, segmentID: Int, heard: String, meant: String) async {
    do {
      try await pipeline.correct(noteID: noteID, segmentID: segmentID, heard: heard, meant: meant)
    } catch {
      Self.logger.error("Correcting a word in note \(noteID, privacy: .public) failed: \(error)")
    }
  }
}

extension ChunkReception {
  /// Asks for a background run with a network if a queued Note waits for
  /// one, such as when the app leaves the screen.
  func scheduleBackgroundRetry() async {
    await queuedRetry.schedule()
  }

  /// Tries the queued Notes again from the background processing task.
  func retryQueuedNotesInBackground() async {
    await queuedRetry.runInBackground()
  }
}

extension ChunkReception {
  /// Deletes a Note, such as the one an import the Wearer cancelled had begun.
  func delete(noteID: UUID) async {
    do {
      try await pipeline.delete(noteID: noteID)
    } catch {
      Self.logger.error("Deleting note \(noteID, privacy: .public) failed: \(error)")
    }
  }

  /// Receives a Chunk recorded on this iPhone, or cut from an imported file,
  /// the way a Watch Chunk is received. Returns once it is stored.
  func receive(_ chunk: Chunk) async throws {
    try await pipeline.receive(chunk)
    await queuedRetry.schedule()
  }
}
