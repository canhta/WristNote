/// The identity a Rule uses to target a Destination, independent of which
/// adapter delivers to it (ADR-0004).
public struct DestinationID: RawRepresentable, Hashable, Codable, Sendable {
  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

  public init(_ rawValue: String) {
    self.init(rawValue: rawValue)
  }
}

extension DestinationID {
  public static let reminders = DestinationID("reminders")
  public static let webhook = DestinationID("webhook")
}
