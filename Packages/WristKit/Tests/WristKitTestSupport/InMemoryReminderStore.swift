import DestinationKit
import Synchronization

/// A Reminders store that holds reminders in memory, standing in for EventKit.
public final class InMemoryReminderStore: ReminderStore {
  public struct Added: Hashable, Sendable {
    public let reminder: ReminderDraft
    public let listID: String?
  }

  private struct State {
    var grantsAccess: Bool
    var addFails = false
    var accessRequests = 0
    public var added: [Added] = []
  }

  private let state: Mutex<State>
  public let availableLists: [ReminderList]

  public init(grantsAccess: Bool = true, lists: [ReminderList] = []) {
    state = Mutex(State(grantsAccess: grantsAccess))
    availableLists = lists
  }

  public struct AddFailed: Error {}

  public var added: [Added] { state.withLock { $0.added } }
  public var accessRequests: Int { state.withLock { $0.accessRequests } }

  public func failAdding() {
    state.withLock { $0.addFails = true }
  }

  public func requestAccess() async throws -> Bool {
    state.withLock {
      $0.accessRequests += 1
      return $0.grantsAccess
    }
  }

  public func lists() async -> [ReminderList] {
    availableLists
  }

  public func add(_ reminders: [ReminderDraft], toList listID: String?) async throws {
    try state.withLock {
      if $0.addFails { throw AddFailed() }
      $0.added += reminders.map { Added(reminder: $0, listID: listID) }
    }
  }
}
