import Foundation

/// The link back to a Note that a Destination can carry, such as the one on
/// a reminder. The iPhone app opens the Note it names.
public enum NoteLink {
  public static let scheme = "wristnote"
  private static let host = "note"

  /// The link to a Note; nil only if the URL cannot be formed.
  public static func url(for noteID: UUID) -> URL? {
    var components = URLComponents()
    components.scheme = scheme
    components.host = host
    components.path = "/\(noteID.uuidString)"
    return components.url
  }

  /// The Note a link names; nil for any other URL.
  public static func noteID(in url: URL) -> UUID? {
    guard url.scheme == scheme, url.host() == host else { return nil }
    return UUID(uuidString: String(url.path().dropFirst()))
  }
}
