import Foundation
import NoteKit
import Observation
import TransferKit
import os

/// Where a delivery the Wearer asked for on the Watch stands.
enum DeliveryState {
  case asked
  case added
  /// The Note holds nothing the Destination takes.
  case nothingToAdd
  case failed
}

/// The Notes the iPhone sent this Watch, the three most recent shown on the
/// home screen.
@MainActor @Observable
final class WatchNotes {
  static let recentCount = 3

  private(set) var recent: [WatchNote] = []
  /// A Note the Wearer asked to open from a notification; cleared once shown.
  var openRequest: UUID?
  private(set) var problem: LocalizedStringResource?
  /// Changes whenever Evidence clips arrive or expire, so views that show a
  /// play control look again.
  private(set) var evidenceRevision = 0
  /// The Evidence clips the iPhone sent; Evidence replays only while they exist.
  let evidence: ClipStore
  /// Asks the iPhone to delete a Note too; set once the session link exists.
  @ObservationIgnored var requestDeletion: (UUID) -> Void = { _ in }
  /// Asks the iPhone to retry a failed Note; set once the session link exists.
  @ObservationIgnored var requestRetry: (UUID) -> Void = { _ in }
  /// Asks the iPhone to deliver a Note to a Destination; set once the session
  /// link exists.
  @ObservationIgnored var requestDelivery: (DeliveryRequest) -> Void = { _ in }
  /// The deliveries asked for that the iPhone has not answered yet.
  private var asking: Set<DeliveryRequest> = []

  @ObservationIgnored private let store: WatchNoteStore?
  private let logger = Logger(category: "WatchNotes")

  init() {
    do {
      store = try WatchNoteStore.applicationSupport()
    } catch {
      store = nil
      problem = LocalizedStringResource("Can't open your Notes.")
      logger.error("Note store unavailable: \(error)")
    }
    do {
      evidence = try ClipStore.applicationSupport("Evidence")
    } catch {
      // Without Application Support nothing is kept; clips land nowhere.
      evidence = ClipStore(
        directory: FileManager.default.temporaryDirectory.appending(path: "Evidence"))
      logger.error("Evidence store unavailable: \(error)")
    }
    reload()
  }

  /// The clip that replays an Item's Evidence, while the iPhone still has
  /// the Recording audio.
  func evidenceClip(noteID: UUID, item: Int) -> URL? {
    _ = evidenceRevision
    return evidence.clip(for: EvidenceClipKey(noteID: noteID, item: item))
  }

  func evidenceChanged() {
    evidenceRevision += 1
  }

  func received(_ note: WatchNote) {
    do {
      try store?.save(note)
    } catch {
      logger.error("Note \(note.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  /// Asks the iPhone to reprocess a failed Note, and shows it queued until
  /// the iPhone reports where it is.
  func retry(_ note: WatchNote) {
    requestRetry(note.noteID)
    var queued = note
    queued.status = .queued
    received(queued)
  }

  /// Where a delivery the Wearer asked for stands; nil before it was asked
  /// for.
  func deliveryState(noteID: UUID, destination: DestinationID) -> DeliveryState? {
    if asking.contains(DeliveryRequest(noteID: noteID, destination: destination)) {
      return .asked
    }
    let record = recent.first { $0.noteID == noteID }?.deliveries
      .first { $0.destination == destination }
    return record.map {
      switch $0.outcome {
      case .delivered: .added
      case .nothingToAdd: .nothingToAdd
      case .failed: .failed
      }
    }
  }

  /// Asks the iPhone to deliver a Note to a Destination, and shows it asked
  /// until the iPhone says whether it worked.
  func askForDelivery(noteID: UUID, to destination: DestinationID) {
    let request = DeliveryRequest(noteID: noteID, destination: destination)
    asking.insert(request)
    requestDelivery(request)
  }

  /// The iPhone's answer to a delivery the Wearer asked for.
  func deliveryArrived(_ result: DeliveryResult) {
    asking.remove(DeliveryRequest(noteID: result.noteID, destination: result.destination))
    do {
      try store?.record(result)
    } catch {
      logger.error("Delivery of note \(result.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  func delete(_ noteID: UUID) {
    do {
      try store?.delete(noteID: noteID)
    } catch {
      logger.error("Note \(noteID, privacy: .public) not deleted: \(error)")
      problem = LocalizedStringResource("The Note couldn't be deleted.")
      return
    }
    do {
      try evidence.expire(folder: noteID)
    } catch {
      logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
    }
    requestDeletion(noteID)
    reload()
    evidenceChanged()
  }

  private func reload() {
    do {
      recent = try store?.recent(Self.recentCount) ?? []
    } catch {
      logger.error("Notes unreadable: \(error)")
      problem = LocalizedStringResource("Can't read your Notes.")
    }
  }
}
