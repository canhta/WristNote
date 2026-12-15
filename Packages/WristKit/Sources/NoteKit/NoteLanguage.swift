/// The language the Wearer wants their Notes written in (ADR-0010).
public enum NoteLanguage: String, Codable, CaseIterable, Hashable, Sendable {
  /// The language the Wearer mostly spoke in that Recording.
  case automatic
  case english
  case vietnamese
}

extension NoteLanguage {
  /// The language built-in Templates are read in: this one when the Wearer
  /// chose it, else the app's `interface` language.
  public func templateLanguage(interface: TemplateLanguage) -> TemplateLanguage {
    switch self {
    case .english: .english
    case .vietnamese: .vietnamese
    case .automatic: interface
    }
  }
}
