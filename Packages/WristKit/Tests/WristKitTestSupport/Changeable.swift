import Synchronization

/// A value the test changes while a pipeline reads it, such as the wall clock.
public final class Changeable<Value: Sendable>: Sendable {
  private let value: Mutex<Value>

  public init(_ value: Value) {
    self.value = Mutex(value)
  }

  public var current: Value {
    get { value.withLock { $0 } }
    set { value.withLock { $0 = newValue } }
  }

  /// Changes the value in one step, for callers that run at once.
  public func update(_ change: (inout Value) -> Void) {
    value.withLock { change(&$0) }
  }
}
