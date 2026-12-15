/// The language the Wearer wants their Notes written in (ADR-0010).
public enum NoteLanguage: String, Codable, CaseIterable, Hashable, Sendable {
  /// The language the Wearer mostly spoke in that Recording.
  case automatic
  case english
  case vietnamese
}
