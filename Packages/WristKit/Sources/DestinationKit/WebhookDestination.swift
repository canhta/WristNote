import Foundation
import NoteKit
import os

/// Posts a ready Note to the address the Wearer gave, straight from the
/// iPhone, so any service that starts from a web request can act on it.
public struct WebhookDestination: Destination {
  public let id = DestinationID.webhook
  private let settings: WebhookSettings
  private let client: WebhookClient
  private let locale: Locale
  private let timeZone: TimeZone
  private static let logger = Logger(category: "WebhookDestination")

  public init(
    settings: WebhookSettings, transport: any HTTPTransport, locale: Locale = .current,
    timeZone: TimeZone = .current
  ) {
    self.settings = settings
    client = WebhookClient(transport: transport)
    self.locale = locale
    self.timeZone = timeZone
  }

  public var title: String { localized("Webhook", table: "Destinations", in: locale) }

  /// An address the Keychain can't give yet, as before the first unlock, is
  /// still one the Wearer saved.
  public var isSetUp: Bool {
    do {
      return try settings.connection() != nil
    } catch {
      return true
    }
  }

  public func isEnabled() async -> Bool { settings.isEnabled && isSetUp }

  public func deliver(_ delivery: Delivery) async -> DeliveryStatus {
    let connection: WebhookConnection
    do {
      guard let saved = try settings.connection() else { return .failed }
      connection = saved
    } catch {
      Self.logger.error("Reading the webhook from the Keychain failed: \(error)")
      return .unreachable
    }
    let payload = WebhookPayload(
      delivery, settings.content, locale: locale, timeZone: timeZone)
    switch await client.post(payload, to: connection) {
    case .accepted:
      settings.lastSentAt = .now
      return .delivered
    case .refused: return .failed
    case .unreachable: return .unreachable
    }
  }
}

/// How an address answered a request.
public enum WebhookReply: Hashable, Sendable {
  case accepted
  /// It answered that it will not take the request (an HTTP status).
  case refused(status: Int)
  /// It did not answer, or said to try later.
  case unreachable
}

/// Sends payloads to a webhook. Logs the Note's ID and the HTTP status or
/// error code only: an address is a secret, and a `URLError` names it.
struct WebhookClient: Sendable {
  /// A receiver is asked to take the Note, not to finish with it.
  static let timeout: TimeInterval = 30
  /// The refusals that pass: request timeout, too early, too many requests.
  private static let passing: Set<Int> = [408, 425, 429]

  let transport: any HTTPTransport
  private static let logger = Logger(category: "WebhookClient")

  func post(_ payload: WebhookPayload, to connection: WebhookConnection) async -> WebhookReply {
    var request = URLRequest(url: connection.url, timeoutInterval: Self.timeout)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let token = connection.token {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    do {
      request.httpBody = try payload.json()
      let (_, response) = try await transport.send(request, for: payload.id)
      let status = response.statusCode
      Self.logger.info(
        "Webhook answered \(status, privacy: .public) for \(payload.id, privacy: .public)")
      switch status {
      case 200..<300: return .accepted
      case 500...: return .unreachable
      default: return Self.passing.contains(status) ? .unreachable : .refused(status: status)
      }
    } catch {
      let code = (error as NSError).code
      Self.logger.error(
        "Webhook not reached for \(payload.id, privacy: .public): \(code, privacy: .public)")
      return .unreachable
    }
  }
}
