import Foundation

/// What the Wearer tells the app about themselves so Notes are written for
/// them and their words are heard right: a name, a role, a vocabulary of
/// names and terms and the language of their Notes. Kept on this device in UserDefaults, like the other
/// settings.
public struct Profile: Codable, Hashable, Sendable {
  public var name: String
  public var role: String
  public var vocabulary: [String]
  /// The language Notes are written in; `.automatic` follows the speech.
  public var noteLanguage: NoteLanguage

  public static let defaultsKey = "profile"

  public init(
    name: String = "", role: String = "", vocabulary: [String] = [],
    noteLanguage: NoteLanguage = .automatic
  ) {
    self.name = name
    self.role = role
    self.vocabulary = vocabulary
    self.noteLanguage = noteLanguage
  }

  /// The Wearer's profile, or an empty one before they fill it in.
  public static func stored(in defaults: UserDefaults = .standard) -> Profile {
    defaults.data(forKey: defaultsKey)
      .flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } ?? Profile()
  }

  public func store(in defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey)
  }
}
