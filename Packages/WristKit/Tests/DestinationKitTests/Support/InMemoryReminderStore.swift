import Synchronization

@testable import DestinationKit

/// A Reminders store that holds reminders in memory, standing in for EventKit.
final class InMemoryReminderStore: ReminderStore {
  struct Added: Hashable {
    let reminder: ReminderDraft
    let listID: String?
  }

  private struct State {
    var grantsAccess: Bool
    var addFails = false
    var accessRequests = 0
    var added: [Added] = []
  }

  private let state: Mutex<State>
  let availableLists: [ReminderList]

  init(grantsAccess: Bool = true, lists: [ReminderList] = []) {
    state = Mutex(State(grantsAccess: grantsAccess))
    availableLists = lists
  }

  struct AddFailed: Error {}

  var added: [Added] { state.withLock { $0.added } }
  var accessRequests: Int { state.withLock { $0.accessRequests } }

  func failAdding() {
    state.withLock { $0.addFails = true }
  }

  func requestAccess() async throws -> Bool {
    state.withLock {
      $0.accessRequests += 1
      return $0.grantsAccess
    }
  }

  func lists() async -> [ReminderList] {
    availableLists
  }

  func add(_ reminders: [ReminderDraft], toList listID: String?) async throws {
    try state.withLock {
      if $0.addFails { throw AddFailed() }
      $0.added += reminders.map { Added(reminder: $0, listID: listID) }
    }
  }
}
