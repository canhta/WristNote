import Foundation
import Network

/// `NetworkPath` over `NWPathMonitor`.
public struct NetworkPathMonitor: NetworkPath {
  private let monitor = NWPathMonitor()

  public init() {}

  public func start(_ changed: @escaping @Sendable (_ isSatisfied: Bool) async -> Void) {
    monitor.pathUpdateHandler = { path in
      let isSatisfied = path.status == .satisfied
      Task { await changed(isSatisfied) }
    }
    monitor.start(queue: DispatchQueue(label: "com.canhta.wristnote.network"))
  }
}
