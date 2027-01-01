import Foundation

/// The HTTP layer an Engine or Destination adapter talks through, so tests can
/// stand in for the network.
public protocol HTTPTransport: Sendable {
  /// Sends `request`, made for the Note `noteID`, and returns the reply.
  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse)
}

/// The real HTTP layer.
public struct URLSessionTransport: HTTPTransport {
  private let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  public func send(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await session.data(for: request)
    guard let response = response as? HTTPURLResponse else {
      throw URLError(.badServerResponse)
    }
    return (data, response)
  }
}
