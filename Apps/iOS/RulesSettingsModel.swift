import DestinationKit
import Foundation
import NoteKit
import Observation

/// A Destination the Wearer can send Notes to from a Rule.
struct DestinationChoice: Identifiable, Hashable {
  let id: DestinationID
  let title: String
}

/// The Wearer's Rules as the settings screen edits them. Every change is
/// saved at once; the pipeline reads the stored Rules for the next Note.
@MainActor @Observable
final class RulesSettingsModel {
  private(set) var rules: [Rule] {
    didSet { Rule.store(rules) }
  }

  let destinations: [DestinationChoice]

  init(destinations: [any Destination]) {
    self.destinations = destinations.map { DestinationChoice(id: $0.id, title: $0.title) }
    rules = Rule.stored()
  }

  func add(_ rule: Rule) {
    rules.append(rule)
  }

  func update(_ rule: Rule) {
    rules.update(rule)
  }

  func remove(atOffsets offsets: IndexSet) {
    rules.remove(atOffsets: offsets)
  }

  func title(ofDestination id: DestinationID) -> String {
    destinations.first { $0.id == id }?.title ?? id.rawValue
  }

  /// What the Wearer calls a Template a Rule picks, in the app's language.
  func title(ofTemplate id: TemplateID) -> String {
    TemplateSettings.stored().template(id, in: TemplateLanguage(locale: .current))?.name
      ?? "Deleted Template"
  }
}
