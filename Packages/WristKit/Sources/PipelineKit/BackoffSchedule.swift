import Foundation

/// How long the pipeline waits before it asks the Engine again for a Note
/// that could not be made for lack of a network: the wait doubles with each
/// failed attempt up to a cap, and after `maxAttempts` the Note fails.
public struct BackoffSchedule: Hashable, Sendable {
  public let base: TimeInterval
  public let cap: TimeInterval
  public let maxAttempts: Int

  public init(base: TimeInterval, cap: TimeInterval, maxAttempts: Int) {
    self.base = base
    self.cap = cap
    self.maxAttempts = maxAttempts
  }

  /// One minute doubling to one hour, ten attempts: about four hours offline
  /// before the Wearer is asked to Retry.
  public static let standard = BackoffSchedule(base: 60, cap: 3600, maxAttempts: 10)

  /// The wait after the `attempt`th failed attempt (1-based); nil once the
  /// attempts are used up.
  public func delay(afterAttempt attempt: Int) -> TimeInterval? {
    guard attempt >= 1, attempt < maxAttempts else { return nil }
    return min(base * pow(2, Double(attempt - 1)), cap)
  }
}
