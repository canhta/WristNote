import Foundation
import Testing

@testable import NoteKit

@Suite struct ProfileTests {
  func defaults() throws -> UserDefaults {
    let name = "ProfileTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  @Test func beforeTheWearerFillsItInTheProfileIsEmpty() throws {
    let profile = Profile.stored(in: try defaults())

    #expect(profile == Profile())
    #expect(profile.name.isEmpty && profile.role.isEmpty && profile.vocabulary.isEmpty)
  }

  @Test func theStoredProfileComesBackAsSaved() throws {
    let defaults = try defaults()
    let profile = Profile(name: "Huy", role: "Product manager", vocabulary: ["Kubernetes", "Lan"])

    profile.store(in: defaults)

    #expect(Profile.stored(in: defaults) == profile)
  }

  @Test func theNoteLanguageIsAutomaticUntilTheWearerChoosesOne() throws {
    #expect(Profile().noteLanguage == .automatic)
  }

  @Test func aChosenNoteLanguageComesBackAsSaved() throws {
    let defaults = try defaults()

    Profile(noteLanguage: .vietnamese).store(in: defaults)

    #expect(Profile.stored(in: defaults).noteLanguage == .vietnamese)
  }
}
