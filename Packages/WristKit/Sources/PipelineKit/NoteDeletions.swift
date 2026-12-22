import Foundation
import Observation

/// The Notes the Wearer deleted on this iPhone, as Mail deletes: hidden at
/// once with an Undo, and deleted for good, with their Recordings, here and
/// on the Watch (`NoteCommands.delete`), only when the Undo window closes or
/// the app goes to the background. Until then nothing is touched: the store,
/// the audio, the Watch and Reminders are as they were, so Undo brings the
/// Notes back whole. Every way the Wearer deletes a Note on the iPhone (a
/// row's swipe or context menu, Select, the Note's More) comes here.
@MainActor @Observable
public final class NoteDeletions {
  /// One deletion the Wearer can still take back.
  public struct Offer: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let noteIDs: [UUID]
  }

  /// How long Undo is offered.
  public static let window = Duration.seconds(6)

  /// The Notes the screens leave out: deleted, for good or not yet. One
  /// deleted for good stays here, so it never shows again while the
  /// screens catch up with the store.
  public private(set) var hidden: Set<UUID> = []
  /// The last deletion, while Undo can take it back.
  public private(set) var offer: Offer?

  @ObservationIgnored private let delete: @Sendable (UUID) async -> Void
  @ObservationIgnored private let wait: @Sendable () async throws -> Void
  @ObservationIgnored private var expiry: Task<Void, Never>?
  /// The hidden Notes not yet deleted for good, nor being deleted.
  @ObservationIgnored private var pending: Set<UUID> = []

  /// - Parameter wait: Returns when the Undo window has closed; throws when
  ///   it is cancelled.
  public init(
    commands: NoteCommands,
    wait: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: window) }
  ) {
    delete = { await commands.delete(noteID: $0) }
    self.wait = wait
  }

  /// Hides `noteIDs` and offers Undo for them. A deletion still on offer is
  /// made for good first, as Mail's next deletion replaces its Undo.
  public func delete(_ noteIDs: [UUID]) {
    let noteIDs = noteIDs.filter { !hidden.contains($0) }
    guard !noteIDs.isEmpty else { return }
    if let offer { commitLater(offer) }
    hidden.formUnion(noteIDs)
    pending.formUnion(noteIDs)
    let offer = Offer(id: UUID(), noteIDs: noteIDs)
    self.offer = offer
    expiry = Task { [wait] in
      guard (try? await wait()) != nil else { return }
      await self.expire(offer)
    }
  }

  /// Brings back the Notes of the deletion on offer, untouched.
  public func undo() {
    guard let offer else { return }
    expiry?.cancel()
    expiry = nil
    self.offer = nil
    hidden.subtract(offer.noteIDs)
    pending.subtract(offer.noteIDs)
  }

  /// Deletes for good every Note not yet deleted, Undo or not, as when the
  /// app goes to the background, and returns once they are gone.
  public func commit() async {
    expiry?.cancel()
    expiry = nil
    offer = nil
    await deleteForGood(Array(pending))
  }

  private func expire(_ expired: Offer) async {
    guard offer == expired else { return }
    offer = nil
    expiry = nil
    await deleteForGood(expired.noteIDs)
  }

  private func commitLater(_ committed: Offer) {
    expiry?.cancel()
    expiry = nil
    offer = nil
    Task { await deleteForGood(committed.noteIDs) }
  }

  private func deleteForGood(_ noteIDs: [UUID]) async {
    let noteIDs = noteIDs.filter { pending.contains($0) }
    pending.subtract(noteIDs)
    for noteID in noteIDs { await delete(noteID) }
  }
}
