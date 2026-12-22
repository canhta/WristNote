import Foundation
import NoteKit
import Observation
import os

/// Where a delivery the Wearer asked for on the Watch stands.
public enum DeliveryState: Sendable {
  case asked
  case added
  /// The Note holds nothing the Destination takes.
  case nothingToAdd
  case failed
}

/// The Notes the iPhone sent this Watch, the three most recent shown on the
/// home screen, and the Wearer's requests about them, which go back to the
/// iPhone through `requests`: delete, retry and deliver.
@MainActor @Observable
public final class WatchNotes {
  public static let recentCount = 3

  public private(set) var recent: [WatchNote] = []
  /// A Note the Wearer asked to open from a notification; cleared once shown.
  public var openRequest: UUID?
  public private(set) var problem: LocalizedStringResource?
  /// Changes whenever Evidence clips arrive or expire, so views that show a
  /// play control look again.
  private var evidenceRevision = 0
  /// The Evidence clips the iPhone sent; Evidence replays only while they exist.
  public nonisolated let evidence: ClipStore
  /// The deliveries asked for that the iPhone has not answered yet.
  private var asking: Set<DeliveryRequest> = []

  @ObservationIgnored private let store: WatchNoteStore?
  @ObservationIgnored private let requests: UserInfoOutbox
  private let logger = Logger(category: "WatchNotes")

  /// - Parameters:
  ///   - store: Where the Notes are kept; nil when it could not be opened.
  ///   - requests: The way back to the iPhone, kept until it can send.
  public init(store: WatchNoteStore?, evidence: ClipStore, requests: UserInfoOutbox) {
    self.store = store
    self.evidence = evidence
    self.requests = requests
    if store == nil {
      problem = LocalizedStringResource(
        "Can’t open Notes.", table: "WatchNotes", bundle: .atURL(Bundle.module.bundleURL))
    }
    reload()
  }

  /// The Notes and Evidence in the app's Application Support folder.
  public convenience init(requests: UserInfoOutbox) {
    let logger = Logger(category: "WatchNotes")
    let store: WatchNoteStore?
    do {
      store = try WatchNoteStore.applicationSupport()
    } catch {
      store = nil
      logger.error("Note store unavailable: \(error)")
    }
    let evidence: ClipStore
    do {
      evidence = try ClipStore.applicationSupport("Evidence")
    } catch {
      // Without Application Support nothing is kept; clips land nowhere.
      evidence = ClipStore(
        directory: FileManager.default.temporaryDirectory.appending(path: "Evidence"))
      logger.error("Evidence store unavailable: \(error)")
    }
    self.init(store: store, evidence: evidence, requests: requests)
  }

  /// The clip that replays an Item's Evidence, while the iPhone still has
  /// the Recording audio.
  public func evidenceClip(noteID: UUID, item: Int) -> URL? {
    _ = evidenceRevision
    return evidence.clip(for: EvidenceClipKey(noteID: noteID, item: item))
  }

  /// Clips of a Note arrived or expired.
  public func evidenceChanged() {
    evidenceRevision += 1
  }

  /// The iPhone's Note, or a status of one on its way.
  public func received(_ note: WatchNote) {
    do {
      try store?.save(note)
    } catch {
      logger.error("Note \(note.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  /// Asks the iPhone to reprocess a failed Note, and shows it queued until
  /// the iPhone reports where it is.
  public func retry(_ note: WatchNote) {
    requests.send(WatchNote.retryUserInfo(noteID: note.noteID))
    var queued = note
    queued.status = .queued
    received(queued)
  }

  /// Where a delivery the Wearer asked for stands; nil before it was asked
  /// for.
  public func deliveryState(noteID: UUID, destination: DestinationID) -> DeliveryState? {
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
  public func askForDelivery(noteID: UUID, to destination: DestinationID) {
    let request = DeliveryRequest(noteID: noteID, destination: destination)
    asking.insert(request)
    requests.send(request.userInfo)
  }

  /// The iPhone's answer to a delivery the Wearer asked for.
  public func deliveryArrived(_ result: DeliveryResult) {
    asking.remove(DeliveryRequest(noteID: result.noteID, destination: result.destination))
    do {
      try store?.record(result)
    } catch {
      logger.error("Delivery of note \(result.noteID, privacy: .public) not saved: \(error)")
    }
    reload()
  }

  /// Deletes the Note and its Evidence clips here, and asks the iPhone to
  /// delete it too. A Note that could not be deleted here stays, and the
  /// iPhone is not asked.
  public func delete(_ noteID: UUID) {
    do {
      try store?.delete(noteID: noteID)
    } catch {
      logger.error("Note \(noteID, privacy: .public) not deleted: \(error)")
      problem = LocalizedStringResource(
        "Couldn’t delete the Note.", table: "WatchNotes", bundle: .atURL(Bundle.module.bundleURL))
      return
    }
    do {
      try evidence.expire(folder: noteID)
    } catch {
      logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
    }
    requests.send(WatchNote.deletionUserInfo(noteID: noteID))
    reload()
    evidenceChanged()
  }

  /// The Wearer deleted the Note on the iPhone: it goes here too, with its
  /// Evidence clips.
  public func deletedOnPhone(_ noteID: UUID) {
    do {
      try store?.delete(noteID: noteID)
    } catch {
      logger.error("Note \(noteID, privacy: .public) not deleted: \(error)")
    }
    do {
      try evidence.expire(folder: noteID)
    } catch {
      logger.error("Evidence of note \(noteID, privacy: .public) not deleted: \(error)")
    }
    reload()
    evidenceChanged()
  }

  private func reload() {
    do {
      recent = try store?.recent(Self.recentCount) ?? []
    } catch {
      logger.error("Notes unreadable: \(error)")
      problem = LocalizedStringResource(
        "Can’t read Notes.", table: "WatchNotes", bundle: .atURL(Bundle.module.bundleURL))
    }
  }
}
