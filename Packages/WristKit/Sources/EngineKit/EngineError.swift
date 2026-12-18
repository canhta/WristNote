/// Why an Engine could not make a Note. Carries no Note content.
public enum EngineError: Error, Equatable, Sendable {
  /// The key was missing, wrong or revoked (HTTP 401).
  case invalidKey
  /// The key's account has no quota or credit left.
  case quotaExceeded
  /// Too many requests, still after every retry.
  case rateLimited
  /// The service refused the request as invalid; `param` names the offending
  /// field when the service says so.
  case rejected(status: Int, code: String?, param: String?)
  /// The service failed (5xx), still after every retry.
  case serviceUnavailable(status: Int)
  /// The network failed, still after every retry.
  case network
  /// The model declined to write the Note.
  case refused
  /// The model stopped before the Note was complete.
  case incomplete(reason: String?)
  /// The reply did not have the documented shape.
  case malformedResponse
  /// The model configuration has no extraction model for this route yet.
  case noExtractionModel
  /// A prompt resource is missing from the app bundle.
  case missingPrompt(String)
  /// The on-device model or its assets are not ready yet, or it took too
  /// long; it may be ready later.
  case modelUnavailable
  /// The on-device transcriber or model does not handle the language.
  case unsupportedLanguage

  /// Whether another attempt may succeed.
  public var isRetryable: Bool {
    switch self {
    case .rateLimited, .serviceUnavailable, .network, .modelUnavailable: true
    default: false
    }
  }
}
