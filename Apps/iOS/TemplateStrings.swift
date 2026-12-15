import NoteKit
import SwiftUI

/// The Templates screens keep their words in `Templates.xcstrings`, in English
/// and Vietnamese, a string table of its own so it grows with the feature.
extension Text {
  /// Text from the Templates table.
  init(template key: LocalizedStringKey) {
    self.init(key, tableName: "Templates")
  }
}

/// A string from the Templates table, for what is not a `Text`.
func templateString(_ key: String.LocalizationValue) -> String {
  String(localized: key, table: "Templates")
}

extension Mode {
  /// The Mode's name in the Templates screens: Memo, Meeting or Lecture; an
  /// auto Recording is not one of them until it is written.
  var templateName: String {
    switch self {
    case .memo: templateString("Memo")
    case .meeting: templateString("Meeting")
    case .lecture: templateString("Lecture")
    case .auto: templateString("Auto")
    }
  }
}
