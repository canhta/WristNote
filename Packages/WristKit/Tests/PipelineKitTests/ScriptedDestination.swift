import DestinationKit
import Foundation
import NoteKit
import Synchronization

/// A Destination whose off switch, accepted Items and outcome the test sets,
/// remembering what it was given.
final class ScriptedDestination: Destination {
  let id: DestinationID
  var title: String { id.rawValue }
  let takesToDos: Bool
  private let state: Mutex<State>

  private struct State {
    var isEnabled: Bool
    var status: DeliveryStatus
    var deliveries: [Delivery] = []
    var gate: Gate?
  }

  init(
    _ id: String,
    takesToDos: Bool = false,
    isEnabled: Bool = true,
    status: DeliveryStatus = .delivered
  ) {
    self.id = DestinationID(id)
    self.takesToDos = takesToDos
    state = Mutex(State(isEnabled: isEnabled, status: status))
  }

  var deliveries: [Delivery] { state.withLock { $0.deliveries } }

  func turn(on isEnabled: Bool) {
    state.withLock { $0.isEnabled = isEnabled }
  }

  func succeed(_ succeeds: Bool) {
    state.withLock { $0.status = succeeds ? .delivered : .failed }
  }

  /// Holds every later delivery at `gate`; its outcome is what the test has
  /// set by the time it is released.
  func hold(at gate: Gate) {
    state.withLock { $0.gate = gate }
  }

  func isEnabled() async -> Bool {
    state.withLock { $0.isEnabled }
  }

  func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    let gate = state.withLock {
      $0.deliveries.append(delivery)
      return $0.gate
    }
    await gate?.pass()
    return state.withLock { $0.status }
  }
}
