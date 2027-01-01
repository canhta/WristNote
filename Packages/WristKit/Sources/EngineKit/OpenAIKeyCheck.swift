import Foundation
import NoteKit

/// Asks OpenAI whether a key is good before it is saved, with the cheapest
/// authenticated call there is: listing the models (`GET /v1/models`, OpenAI
/// API reference), which bills nothing. Only a refusal stops the key; when
/// OpenAI can't be reached the key is saved, and Recordings wait for it.
public struct OpenAIKeyCheck: Sendable {
  public enum Verdict: Equatable, Sendable {
    /// OpenAI answered and did not refuse the key.
    case accepted
    /// OpenAI refused the key (HTTP 401).
    case refused
    /// OpenAI could not be asked or did not say; the key may be good.
    case unknown
  }

  /// How long the Wearer waits before the key is saved unchecked.
  static let timeout: TimeInterval = 10

  private let transport: any HTTPTransport

  public init(transport: any HTTPTransport) {
    self.transport = transport
  }

  /// What OpenAI says of `key`. The key goes only into the request's
  /// Authorization header.
  public func check(_ key: String) async -> Verdict {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: "models", relativeTo: OpenAIEngine.baseURL)?.absoluteURL else {
      return .unknown
    }
    var request = URLRequest(url: url, timeoutInterval: Self.timeout)
    request.httpMethod = "GET"
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    do {
      // A key check belongs to no Note.
      let (_, response) = try await transport.send(request, for: UUID())
      switch response.statusCode {
      case 200..<300: return .accepted
      case 401: return .refused
      default: return .unknown
      }
    } catch {
      return .unknown
    }
  }
}
