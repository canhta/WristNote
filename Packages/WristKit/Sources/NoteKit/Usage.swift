import Foundation

/// What one Engine run consumed.
public struct Usage: Codable, Hashable, Sendable {
  public let audioSeconds: Double
  /// Tokens per model ID from `ModelConfiguration`.
  public let tokensByModel: [String: TokenUsage]

  public init(audioSeconds: Double, tokensByModel: [String: TokenUsage]) {
    self.audioSeconds = audioSeconds
    self.tokensByModel = tokensByModel
  }

  public static let none = Usage(audioSeconds: 0, tokensByModel: [:])

  /// This usage and `other` added together, model by model.
  public func adding(_ other: Usage) -> Usage {
    Usage(
      audioSeconds: audioSeconds + other.audioSeconds,
      tokensByModel: tokensByModel.merging(other.tokensByModel) { $0.adding($1) }
    )
  }
}

/// The tokens one text model consumed. `cachedInput` is the part of `input`
/// billed at the cached rate, `cacheWrite` the part billed at the cache-write
/// rate.
public struct TokenUsage: Codable, Hashable, Sendable {
  public let input: Int
  public let cachedInput: Int
  public let cacheWrite: Int
  public let output: Int

  public init(input: Int, cachedInput: Int, cacheWrite: Int = 0, output: Int) {
    self.input = input
    self.cachedInput = cachedInput
    self.cacheWrite = cacheWrite
    self.output = output
  }

  func adding(_ other: TokenUsage) -> TokenUsage {
    TokenUsage(
      input: input + other.input,
      cachedInput: cachedInput + other.cachedInput,
      cacheWrite: cacheWrite + other.cacheWrite,
      output: output + other.output
    )
  }
}
