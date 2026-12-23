import Foundation

/// The link back to a Note that a Destination can carry, such as the one on
/// a reminder. The iPhone app opens the Note it names.
public enum NoteLink {
  public static let scheme = "wristnote"
  private static let host = "note"
  private static let remedyItem = "setup"

  /// The link to a Note, with a remedy's screen open over it when one is
  /// named; nil only if the URL cannot be formed.
  public static func url(for noteID: UUID, opening remedy: SetupRemedy? = nil) -> URL? {
    var components = URLComponents()
    components.scheme = scheme
    components.host = host
    components.path = "/\(noteID.uuidString)"
    components.queryItems = remedy.map { [URLQueryItem(name: remedyItem, value: $0.rawValue)] }
    return components.url
  }

  /// The Note a link names; nil for any other URL.
  public static func noteID(in url: URL) -> UUID? {
    guard url.scheme == scheme, url.host() == host else { return nil }
    return UUID(uuidString: String(url.path().dropFirst()))
  }

  /// The remedy a Note link opens over its Note, if it names one.
  public static func remedy(in url: URL) -> SetupRemedy? {
    guard noteID(in: url) != nil else { return nil }
    return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
      .first { $0.name == remedyItem }?.value.flatMap(SetupRemedy.init)
  }
}
