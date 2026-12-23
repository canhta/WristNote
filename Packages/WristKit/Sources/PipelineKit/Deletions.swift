import Foundation
import NoteKit
import Observation
import SwiftData

/// What the Wearer deleted on this iPhone, as Mail deletes: Notes, and wrong
/// to-dos of a Note, hidden at once with an Undo, and deleted for good only
/// when the Undo window closes or the app goes to the background: a Note with
/// its Recording, here and on the Watch (`NoteCommands.delete`); a to-do from
/// its Note and the Watch, a reminder made of it staying in Reminders
/// (`NoteCommands.deleteToDo`). Until then nothing is touched: the store, the
/// audio, the Watch and Reminders are as they were, so Undo brings back what
/// was deleted whole. Every way the Wearer deletes a Note or a to-do on the
/// iPhone comes here, and each deletion is also the window's Undo (shake).
@MainActor @Observable
public final class Deletions {
  /// One thing the Wearer deleted.
  public enum Deleted: Hashable, Sendable {
    case note(UUID)
    /// A to-do, by its kind (which the Undo bar names) and its place in its
    /// Note, which stays the same when other Items go.
    case toDo(ItemKind, position: Int, noteID: UUID)
  }

  /// One deletion the Wearer can still take back.
  public struct Offer: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let deleted: [Deleted]
  }

  /// How long Undo is offered, unless assistive technology keeps it open.
  public static let window = Duration.seconds(6)

  /// What the screens leave out: deleted, for good or not yet. What was
  /// deleted for good stays here, so it never shows again while the screens
  /// catch up with the store.
  public private(set) var hidden: Set<Deleted> = []
  /// The last deletion, while Undo can take it back.
  public private(set) var offer: Offer?

  @ObservationIgnored private let deleteForGood: @Sendable (Deleted) async -> Void
  @ObservationIgnored private let keepsOpen: @MainActor () -> Bool
  @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
  @ObservationIgnored private var expiry: Task<Void, Never>?
  @ObservationIgnored private weak var undoManager: UndoManager?
  /// What is hidden but not yet deleted for good, nor being deleted.
  @ObservationIgnored private var pending: Set<Deleted> = []

  /// - Parameters:
  ///   - keepsOpen: True while VoiceOver or Switch Control runs: Undo is then
  ///     offered until the Wearer's next action (`wearerMovedOn`), not for a
  ///     time they may not have (WCAG 2.2.1).
  ///   - sleep: Returns once a duration has passed; throws when cancelled.
  public init(
    commands: NoteCommands,
    keepsOpen: @escaping @MainActor () -> Bool = { false },
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    deleteForGood = { deleted in
      switch deleted {
      case .note(let noteID): await commands.delete(noteID: noteID)
      case .toDo(_, let position, let noteID): await commands.deleteToDo(position, ofNote: noteID)
      }
    }
    self.keepsOpen = keepsOpen
    self.sleep = sleep
  }

  /// Whether `note` is deleted, for good or still on offer.
  public func isHidden(_ note: Note) -> Bool {
    hidden.contains(.note(note.id))
  }

  /// Whether `item`, a to-do, is deleted, or its Note is.
  func isHidden(_ item: Item) -> Bool {
    guard let note = item.note else { return false }
    return isHidden(note)
      || hidden.contains(.toDo(item.kind, position: item.position, noteID: note.id))
  }

  /// The Notes of `notes` a screen lists for `search`, in the order given:
  /// none that is deleted, none in which nothing was heard, and while the
  /// Wearer searches only ready ones, since a search looks in what the Notes
  /// say.
  public func listed(_ notes: [Note], for search: NoteSearch = NoteSearch()) -> [Note] {
    search.results(
      from: notes.filter {
        !isHidden($0) && !$0.heardNothing && (search.isEmpty || $0.status == .ready)
      })
  }

  /// The to-dos a screen shows for `note`: open first, then by due date and
  /// priority, less those deleted.
  public func toDos(of note: Note) -> [Item] {
    ToDoOrder.sorted(note.orderedItems).filter { !isHidden($0) }
  }

  /// Up Next across `notes`, less what is deleted, so the next to-do takes a
  /// deleted one's place. A to-do in `keeping` stays though it is ticked.
  public func upNext(in notes: [Note], keeping: Set<PersistentIdentifier> = []) -> [Item] {
    ToDoOrder.upNext(in: notes, keeping: keeping, leavingOut: isHidden)
  }

  /// Hides `deleted` and offers Undo for it, on the bar and as `undoManager`'s
  /// action named `actionName`. A deletion still on offer is made for good
  /// first, as Mail's next deletion replaces its Undo.
  public func delete(_ deleted: [Deleted], undoManager: UndoManager?, actionName: String) {
    let deleted = deleted.filter { !hidden.contains($0) }
    guard !deleted.isEmpty else { return }
    if let offer { closeLater(offer) }
    hidden.formUnion(deleted)
    pending.formUnion(deleted)
    let offer = Offer(id: UUID(), deleted: deleted)
    self.offer = offer
    if let undoManager {
      undoManager.registerUndo(withTarget: self) { deletions in
        MainActor.assumeIsolated { deletions.undo() }
      }
      undoManager.setActionName(actionName)
      self.undoManager = undoManager
    }
    expiry = Task { [sleep, keepsOpen] in
      do {
        while keepsOpen() { try await sleep(.seconds(1)) }
        try await sleep(Self.window)
      } catch {
        return
      }
      await self.expire(offer)
    }
  }

  /// Brings back what the deletion on offer hid, untouched.
  public func undo() {
    guard let offer else { return }
    withdraw()
    hidden.subtract(offer.deleted)
    pending.subtract(offer.deleted)
  }

  /// The Wearer did something else, such as opening a screen: an Undo kept
  /// open for assistive technology closes, and its deletion is made for good.
  /// Otherwise the Undo window runs its time.
  public func wearerMovedOn() {
    guard let offer, keepsOpen() else { return }
    closeLater(offer)
  }

  /// Deletes for good everything not yet deleted, Undo or not, as when the
  /// app goes to the background, and returns once it is gone.
  public func commit() async {
    withdraw()
    await deleteForGood(Array(pending))
  }

  private func expire(_ expired: Offer) async {
    guard offer == expired else { return }
    withdraw()
    await deleteForGood(expired.deleted)
  }

  private func closeLater(_ closed: Offer) {
    withdraw()
    Task { await deleteForGood(closed.deleted) }
  }

  /// Takes the offer off the bar and out of the window's Undo.
  private func withdraw() {
    expiry?.cancel()
    expiry = nil
    offer = nil
    undoManager?.removeAllActions(withTarget: self)
    undoManager = nil
  }

  private func deleteForGood(_ deleted: [Deleted]) async {
    let deleted = deleted.filter { pending.contains($0) }
    pending.subtract(deleted)
    for item in deleted { await deleteForGood(item) }
  }
}
