#if DEBUG
  import Foundation

  /// `-fixtureVietnamese` writes the fixture Notes in Vietnamese, as the
  /// Engine would for a Vietnamese Recording, to check the screens with the
  /// longer words and the stacked diacritics Vietnamese brings.
  enum FixtureLanguage {
    static var isVietnamese: Bool {
      ProcessInfo.processInfo.arguments.contains("-fixtureVietnamese")
    }

    static func pick(_ english: String, _ vietnamese: String) -> String {
      isVietnamese ? vietnamese : english
    }
  }
#endif
