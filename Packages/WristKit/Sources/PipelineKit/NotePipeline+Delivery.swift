import DestinationKit
import Foundation
import NoteKit
import SwiftData
import os

/// Delivering a ready Note: to the Watch, to the Destinations that are on,
/// to the ones the Wearer's Rules name, and on the Wearer's request.
extension NotePipeline {
  /// Sends a Note that just became ready to the Watch, to every Destination
  /// that is on, and to every Destination a matching Rule names.
  func deliverReadyNote(_ note: Note) async throws {
    await watch?.send(Delivery(note, audioDirectory: audioDirectory))
    // A Note made again keeps the deliveries that already succeeded, and is
    // not sent to those Destinations twice.
    var records = note.deliveries.filter(\.succeeded)
    for destination in destinations
    where !records.contains(where: { $0.destination == destination.id }) {
      guard await destination.isEnabled() else { continue }
      if let record = await deliver(
        Delivery(note, audioDirectory: audioDirectory), to: destination)
      {
        records.append(record)
      }
    }
    for destination in ruleTargets(of: note)
    where !records.contains(where: { $0.destination == destination.id }) {
      if let record = await deliver(
        Delivery(note, audioDirectory: audioDirectory), to: destination)
      {
        records.append(record)
      }
    }
    note.deliveries = records
    try modelContext.save()
  }

  /// The Destinations the Wearer's Rules send this Note to, each once, in the
  /// order of the Rules. A Rule whose Destination is not there is skipped.
  func ruleTargets(of note: Note) -> [any Destination] {
    var targets: [any Destination] = []
    for rule in rules() where rule.matches(note) {
      guard let destination = destinations.first(where: { $0.id == rule.destination }),
        !targets.contains(where: { $0.id == destination.id })
      else { continue }
      targets.append(destination)
    }
    return targets
  }

  /// Delivers a ready Note to one Destination because the Wearer asked, such
  /// as from the Watch, even when its off switch is set. A Note the
  /// Destination already has is not delivered again; a failed delivery is
  /// tried again and its record replaced. The Watch always hears how it
  /// went, even when this throws: it waits on the answer.
  public func deliver(noteID: UUID, to destinationID: DestinationID) async throws {
    let outcome: DeliveryOutcome
    do {
      outcome = try await deliverOnRequest(noteID: noteID, to: destinationID)
    } catch {
      watch?.report(DeliveryResult(noteID: noteID, destination: destinationID, outcome: .failed))
      throw error
    }
    watch?.report(DeliveryResult(noteID: noteID, destination: destinationID, outcome: outcome))
  }

  private func deliverOnRequest(noteID: UUID, to destinationID: DestinationID) async throws
    -> DeliveryOutcome
  {
    guard let destination = destinations.first(where: { $0.id == destinationID }),
      let note = try note(noteID), note.status == .ready
    else { return .failed }
    if note.deliveries.contains(where: { $0.destination == destinationID && $0.succeeded }) {
      return .delivered
    }
    guard
      let record = await deliver(Delivery(note, audioDirectory: audioDirectory), to: destination)
    else { return .nothingToAdd }
    note.deliveries =
      note.deliveries.filter { $0.destination != record.destination } + [record]
    try modelContext.save()
    return record.succeeded ? .delivered : .failed
  }

  /// The record of delivering what the Destination takes of a Note; nil when
  /// the Note has none of it.
  func deliver(_ delivery: Delivery, to destination: any Destination) async
    -> DeliveryRecord?
  {
    let delivery = destination.itemKinds.map(delivery.keeping) ?? delivery
    if destination.itemKinds != nil && delivery.items.isEmpty { return nil }
    let status = await destination.deliver(delivery)
    if status == .delivered { markDelivered(delivery, to: destination.id) }
    log.info(
      "Note \(delivery.noteID, privacy: .public) to \(destination.id.rawValue, privacy: .public): \(String(describing: status), privacy: .public)"
    )
    return DeliveryRecord(destination: destination.id, succeeded: status == .delivered)
  }

  /// Records on each Item the Destination received that it has it, so a
  /// re-write keeps that Item as it is (ADR-0012).
  private func markDelivered(_ delivery: Delivery, to destination: DestinationID) {
    guard let note = try? note(delivery.noteID) else { return }
    for item in note.orderedItems
    where delivery.items.contains(item.content) && !item.deliveredTo.contains(destination) {
      item.deliveredTo.append(destination)
    }
  }
}
