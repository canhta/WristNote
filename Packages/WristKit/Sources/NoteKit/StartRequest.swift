import Foundation

/// A request from outside the Watch app (a complication tap) to start a
/// Recording in a Mode. It travels as a link because that is all a
/// complication can send.
public struct StartRequest: Equatable, Sendable {
  public static let scheme = "wristnote"
  public static let host = "record"

  public var mode: Mode

  public init(mode: Mode) {
    self.mode = mode
  }

  public var url: URL {
    var components = URLComponents()
    components.scheme = Self.scheme
    components.host = Self.host
    components.queryItems = [URLQueryItem(name: "mode", value: mode.rawValue)]
    return components.url ?? URL(fileURLWithPath: "/")
  }

  /// Nil unless the link is a start request. A link without a Mode starts an `auto` Recording.
  public init?(url: URL) {
    guard url.scheme == Self.scheme, url.host() == Self.host else { return nil }
    let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?
      .queryItems?.first { $0.name == "mode" }?.value
    guard let name else {
      mode = .auto
      return
    }
    guard let mode = Mode(rawValue: name) else { return nil }
    self.mode = mode
  }
}
