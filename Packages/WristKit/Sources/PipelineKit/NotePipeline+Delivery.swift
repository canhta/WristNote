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
  /// matching Rule names. A Note in which nothing was heard goes to the Watch
  /// alone, which shows it as done. A to-do Destination that fails says so once. Stops
  /// where it is once the Note is deleted or made again, which delivers it.
  /// The Note stays `isDeliveryPending` until all of it is done, so a launch
  /// after a kill does it again, less the Destinations that have the Note.
  func deliverReadyNote(_ noteID: UUID) async throws {
    guard let note = try note(noteID), note.status == .ready else { return }
    // A Note made again keeps the deliveries that already succeeded, and is
    // not sent to those Destinations twice.
    note.forgetFailedDeliveries()
    let madeAt = note.processedAt
    try modelContext.save()
    let delivered = Set(note.deliveries.map(\.destination))
    let ready = Delivery(note, audioDirectory: audioDirectory)
    guard try await awaiting(noteID, in: .ready, { await watch?.send(ready) }) != nil else {
      return
    }
    // Nothing to notify the Wearer of or send on; the Notes list has it.
    if note.heardNothing {
      note.isDeliveryPending = false
      try modelContext.save()
      return
    }
    let told = try await awaiting(noteID, in: .ready) {
      await notifier?.post(
        .ready(ready, showsNoteText: showsNoteText(), now: now(), calendar: wearerCalendar))
      var enabled: [any Destination] = []
      for destination in destinations where !delivered.contains(destination.id) {
        if await destination.isEnabled() { enabled.append(destination) }
      }
      return enabled
    }
    guard let told else { return }
    var targets = try told.outcome.get()
    for destination in ruleTargets(of: told.note)
    where !delivered.contains(destination.id)
      && !targets.contains(where: { $0.id == destination.id })
    {
      targets.append(destination)
    }
    for destination in targets {
      _ = try await deliver(noteID, to: destination, asked: false)
    }
    guard let note = try self.note(noteID), note.status == .ready else { return }
    let toDosFailed = note.deliveries.contains { record in
      !record.succeeded && targets.contains { $0.id == record.destination && $0.takesToDos }
    }
    if toDosFailed {
      await notifyDeliveryFailed(note)
    }
    // A Note made again meanwhile has its own delivery to finish.
    guard let note = try self.note(noteID), note.processedAt == madeAt else { return }
    note.isDeliveryPending = false
    try modelContext.save()
  }

  /// Delivers the ready Notes whose delivery the app was killed in, except
  /// those this run of the app is already delivering.
  func resumeDeliveries() async throws {
    let ready = NoteStatus.ready.rawValue
    let pending = try modelContext.fetch(
      FetchDescriptor<Note>(
        predicate: #Predicate { $0.statusName == ready && $0.isDeliveryPending },
        sortBy: [SortDescriptor(\.recordedAt)])
    ).map(\.id)
    await forEach(pending, "Delivering") { noteID in
      guard beingDelivered.insert(noteID).inserted else { return }
      defer { beingDelivered.remove(noteID) }
      try await deliverReadyNote(noteID)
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
  /// order of the Rules. A Rule whose Destination is not there, or not set
  /// up, is skipped.
  func ruleTargets(of note: Note) -> [any Destination] {
    var targets: [any Destination] = []
    for rule in rules() where rule.matches(note) {
      guard let destination = destinations.first(where: { $0.id == rule.destination }),
        destination.isSetUp,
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
      if let destination = destinations.first(where: { $0.id == destinationID }) {
        outcome = try await deliver(noteID, to: destination, asked: true)
      } else {
        outcome = .failed
      }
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
    guard let destination = destinations.first(where: { $0.id == destinationID }) else {
      return .failed
    }
    return try await deliver(noteID, to: destination, asked: true, toDos: toDos)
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
    let delivery = Delivery(note, audioDirectory: audioDirectory)
    await watch?.send(delivery)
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

  /// Delivers what a Destination takes of a ready Note, and stores how it
  /// went. A Destination that takes to-dos gets those the Wearer chose
  /// (`toDos`), or else the Note's open to-dos of its Template's kinds, less
  /// those it already has; each it receives is marked, so a re-write keeps it as it
  /// is (ADR-0012) and it is never sent there twice (ADR-0013). Any other
  /// Destination gets the whole Note, once. `asked` says the Wearer asked for
  /// it now, rather than the Note having become ready.
  func deliver(
    _ noteID: UUID, to destination: any Destination, asked: Bool, toDos: [ToDoEdit]? = nil
  ) async throws -> DeliveryOutcome {
    try await delivering(noteID, to: destination.id) {
      guard let note = try note(noteID), note.status == .ready else { return .failed }
      var sent = note.orderedItems
      let hasSome = sent.contains { $0.deliveredTo.contains(destination.id) }
      // Its to-dos may have gone before the Note was made again, which leaves
      // only the record to say so.
      if note.deliveries.contains(where: { $0.destination == destination.id && $0.succeeded }),
        !destination.takesToDos || (!asked && !hasSome)
      {
        return .delivered
      }
      var delivery = Delivery(note, audioDirectory: audioDirectory)
      if destination.takesToDos {
        sent = sent.filter { $0.kind.isToDo && !$0.deliveredTo.contains(destination.id) }
        if let toDos {
          sent = toDos.compactMap { edit in
            guard let item = sent.first(where: { $0.position == edit.position }) else { return nil }
            edit.apply(to: item)
            return item
          }
          try modelContext.save()
        } else {
          sent = sent.filter { note.toDoKinds.contains($0.kind) && !$0.isDone }
        }
        // Nothing new to send: its to-dos are there already, or it has none.
        guard !sent.isEmpty else { return hasSome ? .delivered : .nothingToAdd }
        delivery = delivery.keeping(sent.map(\.content))
      }
      let sentIDs = Set(sent.map(\.persistentModelID))

      let run = try await awaiting(noteID, in: nil) { await destination.deliver(delivery) }
      // Stored even when the Note is being made again: it is there by now.
      guard let run else { return .failed }
      let status = try run.outcome.get()
      let succeeded = status == .delivered
      if succeeded {
        for item in run.note.items ?? []
        where sentIDs.contains(item.persistentModelID)
          && !item.deliveredTo.contains(destination.id)
        {
          item.deliveredTo.append(destination.id)
        }
      }
      var record = DeliveryRecord(destination: destination.id, succeeded: succeeded)
      if status == .unreachable {
        // Asked for by the Wearer, it starts a fresh set of attempts.
        let earlier = run.note.deliveries.first { $0.destination == destination.id }
        let attempts = (asked ? 0 : earlier?.failedAttempts ?? 0) + 1
        if let delay = backoff.delay(afterAttempt: attempts) {
          record.failedAttempts = attempts
          record.retryAt = now().addingTimeInterval(delay)
        }
      }
      run.note.record(record)
      try modelContext.save()
      log.info(
        "Note \(noteID, privacy: .public) to \(destination.id.rawValue, privacy: .public): \(succeeded ? "delivered" : "failed", privacy: .public)"
      )
      if succeeded {
        await notifier?.remove([NoteNotificationContent.deliveryFailedIdentifier(noteID)])
      }
      return succeeded ? .delivered : .failed
    }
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
