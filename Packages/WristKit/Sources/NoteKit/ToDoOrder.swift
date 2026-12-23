import Foundation
import SwiftData

/// The order the Wearer meets to-dos in: what is open before what is done,
/// then what is due soonest, then what matters most.
public enum ToDoOrder {
  /// A Note's to-dos: open first, then by due date (soonest first, undated
  /// last), then by priority (high first, none last), then as drafted.
  public static func sorted(_ items: [Item]) -> [Item] {
    items.filter(\.kind.isToDo).sorted { lhs, rhs in
      if lhs.isDone != rhs.isDone { return !lhs.isDone }
      if let order = precedes(lhs, rhs) { return order }
      return lhs.position < rhs.position
    }
  }

  /// The open to-dos of the ready Notes that come up next, at most `count`:
  /// due soonest first, then by priority, then from the newest Note. A to-do
  /// in `keeping` holds its place though it is ticked, as a ticked reminder
  /// stays a moment before it leaves. A to-do `isHidden` says is hidden takes
  /// no place.
  public static func upNext(
    in notes: [Note], count: Int = 3, keeping: Set<PersistentIdentifier> = [],
    leavingOut isHidden: (Item) -> Bool = { _ in false }
  ) -> [Item] {
    let open = notes.filter { $0.status == .ready }
      .flatMap { note in
        note.orderedItems.filter {
          $0.kind.isToDo && (!$0.isDone || keeping.contains($0.persistentModelID)) && !isHidden($0)
        }
      }
    let sorted = open.sorted { lhs, rhs in
      if let order = precedes(lhs, rhs) { return order }
      let lhsDate = lhs.note?.recordedAt ?? .distantPast
      let rhsDate = rhs.note?.recordedAt ?? .distantPast
      if lhsDate != rhsDate { return lhsDate > rhsDate }
      return lhs.position < rhs.position
    }
    return Array(sorted.prefix(count))
  }

  /// Due soonest first, undated last; then high priority first, none last.
  /// Nil when neither tells the two apart.
  private static func precedes(_ lhs: Item, _ rhs: Item) -> Bool? {
    switch (lhs.due, rhs.due) {
    case (let left?, let right?) where left != right: return left < right
    case (.some, nil): return true
    case (nil, .some): return false
    default: break
    }
    let left = rank(lhs.priority)
    let right = rank(rhs.priority)
    return left == right ? nil : left < right
  }

  private static func rank(_ priority: ItemPriority?) -> Int {
    switch priority {
    case .high: 0
    case .medium: 1
    case .low: 2
    case nil: 3
    }
  }
}
