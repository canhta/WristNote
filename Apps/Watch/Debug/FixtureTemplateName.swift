#if DEBUG
  import Foundation
  import NoteKit
  import TransferKit

  /// The simulator has no iPhone to send Template names, so
  /// `-fixtureTemplateName "Name"` shows that name under every Mode while a
  /// Recording is open, to check how a long name sits between Mark and Pause.
  enum FixtureTemplateName {
    @MainActor static func installIfAsked(into templates: WatchTemplates) {
      guard let name = UserDefaults.standard.string(forKey: "fixtureTemplateName") else { return }
      templates.apply(
        WatchTemplateNames(
          modes: Dictionary(uniqueKeysWithValues: Mode.allCases.map { ($0, name) }))
      )
    }
  }
#endif
