import DestinationKit
import Foundation
import NoteKit
import SwiftData
import os

/// Waiting for something outside the pipeline. The actor is free while it
/// waits, so another call may delete the Note, make it again or deliver it: a
/// `Note` fetched before an `await` must not be used after it.
extension NotePipeline {
  /// Runs `work`, which waits outside the pipeline for a Note, then reads the
  /// Note again. Nil, whatever `work` came to, when the Note was deleted
  /// meanwhile or is no longer in `status` (nil accepts any): the caller
  /// stops there. `work` takes what it needs from the Note before it waits.
  func awaiting<Value>(
    _ noteID: UUID, in status: NoteStatus?, _ work: () async throws -> Value
  ) async throws -> (note: Note, outcome: Result<Value, any Error>)? {
    let outcome: Result<Value, any Error>
    do {
      outcome = .success(try await work())
    } catch {
      outcome = .failure(error)
    }
    guard let note = try note(noteID) else {
      log.info("Note \(noteID, privacy: .public) was deleted during its work, which is dropped")
      // What the Engine kept for the Note after it was deleted goes too.
      try noteDataRemoved(noteID)
      return nil
    }
    if let status, note.status != status {
      log.info("Note \(noteID, privacy: .public) moved on during its work, which is dropped")
      return nil
    }
    return (note, outcome)
  }

  /// Runs `work` as the only delivery of a Note to a Destination, after any
  /// other one under way: what that one delivered, or failed to, is stored by
  /// then. Held in memory only, so a delivery the app died in holds up
  /// nothing after a relaunch.
  func delivering<Value>(
    _ noteID: UUID, to destination: DestinationID, _ work: () async throws -> Value
  ) async throws -> Value {
    let claim = DeliveryClaim(noteID: noteID, destination: destination)
    while deliveriesUnderWay[claim] != nil {
      await withCheckedContinuation { deliveriesUnderWay[claim]?.append($0) }
    }
    deliveriesUnderWay[claim] = []
    defer {
      for waiting in deliveriesUnderWay.removeValue(forKey: claim) ?? [] { waiting.resume() }
    }
    return try await work()
  }
}

/// A Note on its way to a Destination.
struct DeliveryClaim: Hashable {
  let noteID: UUID
  let destination: DestinationID
}
