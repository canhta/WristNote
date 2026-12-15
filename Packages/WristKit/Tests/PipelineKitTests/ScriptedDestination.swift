import DestinationKit
import Foundation
import NoteKit
import Synchronization

/// A Destination whose off switch, accepted Items and outcome the test sets,
/// remembering what it was given.
final class ScriptedDestination: Destination {
  let id: DestinationID
  var title: String { id.rawValue }
  let itemKinds: Set<ItemKind>?
  private let state: Mutex<State>

  private struct State {
    var isEnabled: Bool
    var status: DeliveryStatus
    var deliveries: [Delivery] = []
  }

  init(
    _ id: String,
    itemKinds: Set<ItemKind>? = nil,
    isEnabled: Bool = true,
    status: DeliveryStatus = .delivered
  ) {
    self.id = DestinationID(id)
    self.itemKinds = itemKinds
    state = Mutex(State(isEnabled: isEnabled, status: status))
  }

  var deliveries: [Delivery] { state.withLock { $0.deliveries } }

  func turn(on isEnabled: Bool) {
    state.withLock { $0.isEnabled = isEnabled }
  }

  func succeed(_ succeeds: Bool) {
    state.withLock { $0.status = succeeds ? .delivered : .failed }
  }

  func isEnabled() async -> Bool {
    state.withLock { $0.isEnabled }
  }

  func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    state.withLock {
      $0.deliveries.append(delivery)
      return $0.status
    }
  }
}
