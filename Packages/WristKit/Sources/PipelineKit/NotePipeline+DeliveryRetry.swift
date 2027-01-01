import DestinationKit
import Foundation
import NoteKit
import SwiftData

/// Deliveries of ready Notes that did not arrive: those waiting for a
/// Destination that could not be reached, and the Wearer's Retry.
extension NotePipeline {
  /// Sends the ready Notes whose wait for a Destination is over, or every
  /// waiting one once the network is back. A Destination the Wearer has
  /// turned off or taken away meanwhile, and that no Rule names, gets
  /// nothing: its deliveries stop waiting.
  func retryDeliveries(networkReturned: Bool = false) async throws {
    let now = now()
    let waiting = try undelivered().flatMap { note in
      note.deliveries.compactMap { record -> (noteID: UUID, record: DeliveryRecord)? in
        guard !record.succeeded, let retryAt = record.retryAt, networkReturned || retryAt <= now
        else { return nil }
        return (note.id, record)
      }
    }
    for (noteID, record) in waiting {
      await forEach([noteID], "Delivering") { noteID in
        try await retry(record, ofNote: noteID)
      }
    }
  }

  private func retry(_ record: DeliveryRecord, ofNote noteID: UUID) async throws {
    let destination = destinations.first { $0.id == record.destination }
    let isOn = await destination?.isEnabled() ?? false
    // Another trigger may have tried it since.
    guard let note = try note(noteID), note.status == .ready, note.deliveries.contains(record)
    else { return }
    if let destination, destination.isSetUp,
      isOn || ruleTargets(of: note).contains(where: { $0.id == destination.id })
    {
      _ = try await deliver(noteID, to: destination, asked: false)
    } else {
      note.record(DeliveryRecord(destination: record.destination, succeeded: false))
      try modelContext.save()
    }
  }

  /// When the next waiting delivery is tried again; nil when none waits.
  func nextDeliveryRetryDate() throws -> Date? {
    try undelivered().flatMap(\.deliveries).compactMap(\.retryAt).min()
  }

  /// Sends a Destination every ready Note it did not get, because the Wearer
  /// asked.
  public func retryFailedDeliveries(to destinationID: DestinationID) async throws {
    guard let destination = destinations.first(where: { $0.id == destinationID }) else { return }
    let failed = try undelivered().filter { note in
      note.deliveries.contains { $0.destination == destinationID && !$0.succeeded }
    }.map(\.id)
    await forEach(failed, "Delivering") { noteID in
      _ = try await deliver(noteID, to: destination, asked: true)
    }
  }

  private func undelivered() throws -> [Note] {
    let ready = NoteStatus.ready.rawValue
    return try modelContext.fetch(
      FetchDescriptor<Note>(
        predicate: #Predicate { $0.statusName == ready && $0.hasFailedDelivery },
        sortBy: [SortDescriptor(\.recordedAt)]))
  }
}
