#if DEBUG
  import Foundation

  /// `-fixtureVietnamese` writes the fixture Notes in Vietnamese, as the
  /// Engine would for a Vietnamese Recording, to check the screens with the
  /// longer words and the stacked diacritics Vietnamese brings.
  enum FixtureLanguage {
    static func pick(_ english: String, _ vietnamese: String) -> String {
      DebugLaunch.current.isVietnamese ? vietnamese : english
    }
  }
#endif
