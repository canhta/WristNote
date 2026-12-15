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
    didSet {
      Rule.store(rules)
      changed()
    }
  }

  /// Called after the Rules change, so the Watch can be told the Template
  /// names the Rules pick.
  @ObservationIgnored var changed: () -> Void = {}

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

  /// Changes the order Rules are tried in: when several pick a Template, the
  /// first one that matches wins.
  func move(fromOffsets source: IndexSet, toOffset destination: Int) {
    rules.move(fromOffsets: source, toOffset: destination)
  }

  func title(ofDestination id: DestinationID) -> String {
    destinations.first { $0.id == id }?.title ?? id.rawValue
  }
}
