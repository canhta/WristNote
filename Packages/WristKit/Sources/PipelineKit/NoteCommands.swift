import DestinationKit
import Foundation
import NoteKit
import TransferKit
import os

/// What the app asks of the pipeline about Notes: from its screens, its
/// notifications, the Watch, and Recordings made or imported on this iPhone.
/// A failure is logged here with the Note's ID only; what the Wearer sees of
/// it is the Note's stored status, except where a command returns or throws.
public struct NoteCommands: Sendable {
  private let pipeline: NotePipeline?
  private let scheduler: PipelineScheduler?
  private static let logger = Logger(category: "NoteCommands")

  public init(pipeline: NotePipeline, scheduler: PipelineScheduler) {
    self.pipeline = pipeline
    self.scheduler = scheduler
  }

  private init() {
    pipeline = nil
    scheduler = nil
  }

  /// With no pipeline to ask, such as when the iPhone's folders could not be
  /// opened: nothing changes, a to-do is not added, a re-write is refused,
  /// and a Chunk is refused so it stays with its Recorder.
  public static let unavailable = NoteCommands()

  /// The pipeline could not be set up, so a Chunk stays where it was.
  public struct Unavailable: Error {}

  /// Receives a Chunk the way a Watch Chunk is received: a Chunk recorded on
  /// this iPhone, cut from an imported file, or from the Watch. Returns once
  /// the pipeline is done with it, which for the last Chunk is a Note later;
  /// `kept` is called as soon as it is stored and its Note is in the list.
  public func receive(_ chunk: Chunk, kept: @Sendable () -> Void = {}) async throws {
    guard let pipeline, let scheduler else { throw Unavailable() }
    do {
      try await pipeline.receive(chunk, kept: kept)
    } catch {
      Self.logger.error(
        "Receiving a Chunk of note \(chunk.metadata.recording.noteID, privacy: .public) failed: \(error)"
      )
      throw error
    }
    await scheduler.handle(.chunkReceived)
  }

  /// Reprocesses a failed Note from its stored audio, or tries a waiting one
  /// now.
  public func retry(noteID: UUID) async {
    await run("Retrying", noteID) { try await $0.retry(noteID: noteID) }
  }

  /// Deletes a Note with its Recording, here and on the Watch: one the
  /// Wearer deleted on either, or the one a cancelled import had begun.
  public func delete(noteID: UUID) async {
    await run("Deleting", noteID) { try await $0.delete(noteID: noteID) }
  }

  /// Gives a ready Note the title the Wearer typed.
  public func rename(noteID: UUID, to title: String) async {
    await run("Renaming", noteID) { try await $0.rename(noteID: noteID, to: title) }
  }

  /// Fixes a misheard word everywhere the Note shows it and learns the right
  /// one. Returns what undoes it; nil when nothing changed.
  public func correct(noteID: UUID, heard: String, meant: String) async -> WordCorrection? {
    guard let pipeline else { return nil }
    do {
      return try await pipeline.correct(noteID: noteID, heard: heard, meant: meant)
    } catch {
      Self.logger.error("Correcting a word in note \(noteID, privacy: .public) failed: \(error)")
      return nil
    }
  }

  /// Puts a Note and the learned term back as they were before a
  /// correction.
  public func undo(_ correction: WordCorrection) async {
    await run("Undoing a correction in", correction.noteID) { try await $0.undo(correction) }
  }

  /// Ticks a to-do of a Note off, or back on.
  public func markDone(_ isDone: Bool, item position: Int, ofNote noteID: UUID) async {
    await run("Ticking an Item of", noteID) {
      try await $0.markDone(isDone, item: position, ofNote: noteID)
    }
  }

  /// Removes a wrong to-do from a Note; its reminder, if any, stays.
  public func deleteToDo(_ position: Int, ofNote noteID: UUID) async {
    await run("Deleting a to-do of", noteID) { try await $0.deleteToDo(position, ofNote: noteID) }
  }

  /// Adds the to-dos the Wearer chose, as they edited them, to Reminders.
  public func addToReminders(_ toDos: [ToDoEdit], ofNote noteID: UUID) async -> DeliveryOutcome {
    guard let pipeline else { return .failed }
    do {
      return try await pipeline.deliver(toDos, ofNote: noteID, to: .reminders)
    } catch {
      Self.logger.error("Adding note \(noteID, privacy: .public) to Reminders failed: \(error)")
      return .failed
    }
  }

  /// Delivers a ready Note to a Destination because the Wearer asked: on
  /// the Watch, or by a button on the Note's notification, where a failure
  /// is notified too since no screen shows it.
  public func deliver(noteID: UUID, to destination: DestinationID, notifyingFailure: Bool) async {
    await run("Delivering", noteID) {
      try await $0.deliver(noteID: noteID, to: destination, notifyingFailure: notifyingFailure)
    }
  }

  /// Sends a Destination every ready Note it did not get, because the Wearer
  /// asked to try again.
  public func retryFailedDeliveries(to destination: DestinationID) async {
    guard let pipeline else { return }
    do {
      try await pipeline.retryFailedDeliveries(to: destination)
    } catch {
      Self.logger.error(
        "Retrying deliveries to \(destination.rawValue, privacy: .public) failed: \(error)")
    }
  }

  /// What `template` would make of a ready Note. The Note is unchanged.
  public func preview(noteID: UUID, template: Template) async throws -> NotePreview {
    guard let pipeline else { throw RewriteError.unavailable }
    return try await pipeline.preview(noteID: noteID, template: template)
  }

  /// Writes a ready Note with another Template, or a one-off instruction.
  public func rewrite(noteID: UUID, with rewrite: TemplateRewrite) async throws {
    guard let pipeline else { throw RewriteError.unavailable }
    try await pipeline.rewrite(noteID: noteID, with: rewrite)
  }

  private func run(
    _ what: String, _ noteID: UUID, _ work: (NotePipeline) async throws -> Void
  ) async {
    guard let pipeline else { return }
    do {
      try await work(pipeline)
    } catch {
      Self.logger.error(
        "\(what, privacy: .public) note \(noteID, privacy: .public) failed: \(error)")
    }
  }
}
