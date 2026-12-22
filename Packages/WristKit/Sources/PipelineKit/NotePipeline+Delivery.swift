import DestinationKit
import Foundation
import NoteKit
import SwiftData
import os

/// Delivering a ready Note: to the Watch, to the Destinations that are on,
/// to the ones the Wearer's Rules name, and on the Wearer's request.
extension NotePipeline {
  /// Sends a Note that just became ready to the Watch, notifies the Wearer,
  /// and sends it to every Destination that is on and every Destination a
  /// matching Rule names. A to-do Destination that fails says so once.
  func deliverReadyNote(_ note: Note) async throws {
    let ready = Delivery(note, audioDirectory: audioDirectory)
    await watch?.send(ready)
    await notifier?.post(
      .ready(ready, showsNoteText: showsNoteText(), now: now(), calendar: wearerCalendar))
    // A Note made again keeps the deliveries that already succeeded, and is
    // not sent to those Destinations twice.
    var records = note.deliveries.filter(\.succeeded)
    for destination in destinations
    where !records.contains(where: { $0.destination == destination.id }) {
      guard await destination.isEnabled() else { continue }
      if let record = await deliver(note, to: destination) {
        records.append(record)
      }
    }
    for destination in ruleTargets(of: note)
    where !records.contains(where: { $0.destination == destination.id }) {
      if let record = await deliver(note, to: destination) {
        records.append(record)
      }
    }
    note.deliveries = records
    try modelContext.save()
    let toDosFailed = records.contains { record in
      !record.succeeded && destinations.contains { $0.id == record.destination && $0.takesToDos }
    }
    if toDosFailed {
      await notifyDeliveryFailed(note)
    }
  }

  /// Tells the Wearer, who is not in the app to see it, that a Note's to-dos
  /// did not reach a Destination; a later success removes it.
  func notifyDeliveryFailed(_ note: Note) async {
    await notifier?.post(
      .deliveryFailed(
        Delivery(note), showsNoteText: showsNoteText(), now: now(), calendar: wearerCalendar))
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
  /// as from the Watch or the Note's notification, even when its off switch
  /// is set. A Destination that takes to-dos gets the Note's to-dos it does
  /// not have yet; a failed delivery is tried again and its record replaced.
  /// The Watch always hears how it went, even when this throws: it waits on
  /// the answer. Asked from a notification, where the Wearer sees no screen,
  /// a failure is notified instead.
  public func deliver(
    noteID: UUID, to destinationID: DestinationID, notifyingFailure: Bool = false
  ) async throws {
    let outcome: DeliveryOutcome
    do {
      outcome = try await deliverOnRequest(noteID: noteID, to: destinationID, chosen: nil)
    } catch {
      watch?.report(DeliveryResult(noteID: noteID, destination: destinationID, outcome: .failed))
      throw error
    }
    watch?.report(DeliveryResult(noteID: noteID, destination: destinationID, outcome: outcome))
    if notifyingFailure, outcome == .failed, let note = try note(noteID) {
      await notifyDeliveryFailed(note)
    }
  }

  /// Delivers the to-dos the Wearer chose on the iPhone Note, each as they
  /// edited it, to a Destination that takes to-dos. Each edit is stored on
  /// its Item first. A to-do the Destination already has, or an Item that is
  /// not a to-do, is passed over, so nothing is added twice.
  @discardableResult
  public func deliver(_ toDos: [ToDoEdit], ofNote noteID: UUID, to destinationID: DestinationID)
    async throws -> DeliveryOutcome
  {
    guard let note = try note(noteID), note.status == .ready else { return .failed }
    let items = note.orderedItems
    var chosen: [Item] = []
    for edit in toDos {
      guard let item = items.first(where: { $0.position == edit.position }), item.kind.isToDo,
        !item.deliveredTo.contains(destinationID)
      else { continue }
      edit.apply(to: item)
      chosen.append(item)
    }
    try modelContext.save()
    return try await deliverOnRequest(noteID: noteID, to: destinationID, chosen: chosen)
  }

  /// Ticks a to-do off, or back on, and shows it so on the Watch.
  public func markDone(_ isDone: Bool, item position: Int, ofNote noteID: UUID) async throws {
    guard let note = try note(noteID),
      let item = note.orderedItems.first(where: { $0.position == position }), item.kind.isToDo,
      item.isDone != isDone
    else { return }
    item.isDone = isDone
    try modelContext.save()
    if note.status == .ready {
      watch?.report(WatchNote(Delivery(note)))
    }
  }

  /// Removes a to-do the Engine got wrong from a ready Note, and shows the
  /// Note without it on the Watch, its Evidence clips sent again since they
  /// go by the Item's place. A reminder it was added as stays in Reminders.
  public func deleteToDo(_ position: Int, ofNote noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .ready,
      let item = note.orderedItems.first(where: { $0.position == position }), item.kind.isToDo
    else { return }
    note.items?.removeAll { $0.position == position }
    modelContext.delete(item)
    try modelContext.save()
    await watch?.send(Delivery(note, audioDirectory: audioDirectory))
    log.info("Deleted a to-do of note \(noteID, privacy: .public)")
  }

  /// Gives a ready Note the title the Wearer typed, and shows it so on the
  /// Watch. A title of only spaces changes nothing.
  public func rename(noteID: UUID, to title: String) throws {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, let note = try note(noteID), note.status == .ready, note.title != title
    else { return }
    note.title = title
    try modelContext.save()
    watch?.report(WatchNote(Delivery(note)))
  }

  private func deliverOnRequest(noteID: UUID, to destinationID: DestinationID, chosen: [Item]?)
    async throws -> DeliveryOutcome
  {
    guard let destination = destinations.first(where: { $0.id == destinationID }),
      let note = try note(noteID), note.status == .ready
    else { return .failed }
    if !destination.takesToDos,
      note.deliveries.contains(where: { $0.destination == destinationID && $0.succeeded })
    {
      return .delivered
    }
    guard let record = await deliver(note, to: destination, chosen: chosen) else {
      // Nothing new to send: its to-dos are there already, or it has none.
      return note.orderedItems.contains { $0.deliveredTo.contains(destinationID) }
        ? .delivered : .nothingToAdd
    }
    note.deliveries =
      note.deliveries.filter { $0.destination != record.destination } + [record]
    try modelContext.save()
    if record.succeeded {
      await notifier?.remove([NoteNotificationContent.deliveryFailedIdentifier(note.id)])
    }
    return record.succeeded ? .delivered : .failed
  }

  /// The record of delivering what the Destination takes of a Note; nil when
  /// there is nothing to send. A Destination that takes to-dos gets the
  /// Items given, or else the Note's to-dos of its Template's kinds, less
  /// those it already has; each it receives is marked so it is never sent
  /// there twice.
  func deliver(_ note: Note, to destination: any Destination, chosen: [Item]? = nil) async
    -> DeliveryRecord?
  {
    var delivery = Delivery(note, audioDirectory: audioDirectory)
    var sent = note.orderedItems
    if destination.takesToDos {
      sent = (chosen ?? sent.filter { note.toDoKinds.contains($0.kind) })
        .filter { $0.kind.isToDo && !$0.deliveredTo.contains(destination.id) }
      guard !sent.isEmpty else { return nil }
      delivery = delivery.keeping(sent.map(\.content))
    }
    let status = await destination.deliver(delivery)
    if status == .delivered {
      // Recorded on each Item, so a re-write keeps it as it is (ADR-0012).
      for item in sent where !item.deliveredTo.contains(destination.id) {
        item.deliveredTo.append(destination.id)
      }
    }
    log.info(
      "Note \(delivery.noteID, privacy: .public) to \(destination.id.rawValue, privacy: .public): \(String(describing: status), privacy: .public)"
    )
    return DeliveryRecord(destination: destination.id, succeeded: status == .delivered)
  }
}

/// A to-do as the Wearer chose to send it: the Item, by its position in the
/// Note, with the title, details, due and priority they may have edited.
public struct ToDoEdit: Hashable, Sendable {
  public var position: Int
  public var title: String
  public var details: String
  public var due: Date?
  public var dueHasTime: Bool
  public var priority: ItemPriority?

  public init(
    position: Int, title: String, details: String, due: Date?, dueHasTime: Bool,
    priority: ItemPriority?
  ) {
    self.position = position
    self.title = title
    self.details = details
    self.due = due
    self.dueHasTime = dueHasTime
    self.priority = priority
  }

  /// The to-do as it stands on its Item.
  public init(_ item: Item) {
    self.init(
      position: item.position, title: item.content.toDoTitle, details: item.details,
      due: item.due, dueHasTime: item.dueHasTime, priority: item.priority)
  }

  func apply(to item: Item) {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty { item.title = title }
    item.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
    item.due = due
    item.dueHasTime = due != nil && dueHasTime
    item.priority = priority
  }
}
