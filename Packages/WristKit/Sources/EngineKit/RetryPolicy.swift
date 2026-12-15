/// How an Engine adapter retries a failed call: up to `maxRetries` more
/// attempts, waiting an exponentially growing, jittered delay before each.
public struct RetryPolicy: Sendable {
  public let maxRetries: Int
  public let baseDelay: Duration
  /// A random fraction in `0..<1`; the delay is scaled by `0.5 + jitter()`.
  public let jitter: @Sendable () -> Double
  public let sleep: @Sendable (Duration) async throws -> Void

  public init(
    maxRetries: Int,
    baseDelay: Duration,
    jitter: @escaping @Sendable () -> Double,
    sleep: @escaping @Sendable (Duration) async throws -> Void
  ) {
    self.maxRetries = maxRetries
    self.baseDelay = baseDelay
    self.jitter = jitter
    self.sleep = sleep
  }

  /// Two retries with jitter, as the spec sets for the OpenAI Engine.
  public static let standard = RetryPolicy(
    maxRetries: 2,
    baseDelay: .seconds(1),
    jitter: { Double.random(in: 0..<1) },
    sleep: { try await Task.sleep(for: $0) }
  )

  /// The wait before retry number `retry` (1-based).
  func delay(beforeRetry retry: Int) -> Duration {
    let exponential = baseDelay * (1 << (retry - 1))
    return exponential * (0.5 + jitter())
  }
}
