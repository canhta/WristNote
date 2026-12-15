import Foundation

/// What a Rule looks for in a Note.
public enum RuleCondition: Codable, Hashable, Sendable {
  /// The Note is in this Series (by `Series.id`).
  case series(UUID)
  /// The Note has this Mode once resolved.
  case mode(Mode)
  /// The Note's title, one-liner, Items or transcript contain this word or
  /// phrase, whole, in any case.
  case word(String)
  /// The title of the calendar event the Recording overlapped contains this
  /// word or phrase, whole, in any case.
  case eventWord(String)
  /// Someone invited to the calendar event the Recording overlapped has this
  /// word or phrase, whole, in their name, in any case.
  case attendee(String)
}

/// What a Rule does with a Note that matches it.
public enum RuleAction: Codable, Hashable, Sendable {
  /// Delivers the Note to this Destination, which the Rule names by identity
  /// (ADR-0004).
  case send(DestinationID)
  /// Writes the Note with this Template (ADR-0012).
  case useTemplate(TemplateID)
}

/// A condition the Wearer sets that sends matching Notes to a Destination or
/// has them written with a Template. Kept on this device in UserDefaults,
/// like the other settings.
public struct Rule: Codable, Hashable, Sendable, Identifiable {
  public var id: UUID
  public var condition: RuleCondition
  public var action: RuleAction

  public static let defaultsKey = "rules"

  public init(id: UUID = UUID(), when condition: RuleCondition, then action: RuleAction) {
    self.id = id
    self.condition = condition
    self.action = action
  }

  public init(id: UUID = UUID(), when condition: RuleCondition, sendTo destination: DestinationID) {
    self.init(id: id, when: condition, then: .send(destination))
  }

  public init(id: UUID = UUID(), when condition: RuleCondition, useTemplate template: TemplateID) {
    self.init(id: id, when: condition, then: .useTemplate(template))
  }

  /// The Destination this Rule sends to; nil for a Rule that picks a Template.
  public var destination: DestinationID? {
    guard case .send(let destination) = action else { return nil }
    return destination
  }

  /// The Template this Rule picks; nil for a Rule that sends.
  public var template: TemplateID? {
    guard case .useTemplate(let template) = action else { return nil }
    return template
  }

  public func matches(_ note: Note) -> Bool {
    matches(RuleSubject(note))
  }

  /// Whether the condition holds for what is known of a Note. Something not
  /// known yet (the Mode of an auto Recording, the words of a Note not yet
  /// written) never matches.
  public func matches(_ subject: RuleSubject) -> Bool {
    switch condition {
    case .series(let seriesID):
      return subject.seriesID == seriesID
    case .mode(let mode):
      return subject.mode == mode
    case .word(let word):
      return subject.texts.containsWhole(word)
    case .eventWord(let word):
      return [subject.event?.title ?? ""].containsWhole(word)
    case .attendee(let name):
      return (subject.event?.attendees ?? []).containsWhole(name)
    }
  }

  /// Whether this Rule looks for a Series that is not among `knownSeries`.
  /// It can never match a Note, so the Wearer should be told, not left with a
  /// Rule that does nothing.
  public func isOrphaned(knownSeries: some Collection<UUID>) -> Bool {
    guard case .series(let seriesID) = condition else { return false }
    return !knownSeries.contains(seriesID)
  }

  /// The Wearer's Rules in the order they made them.
  public static func stored(in defaults: UserDefaults = .standard) -> [Rule] {
    defaults.data(forKey: defaultsKey)
      .flatMap { try? JSONDecoder().decode([Rule].self, from: $0) } ?? []
  }

  public static func store(_ rules: [Rule], in defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(rules), forKey: defaultsKey)
  }
}

/// What a Rule's condition is tested against: a stored Note, or what the
/// pipeline knows of one before it is written.
public struct RuleSubject: Hashable, Sendable {
  public var seriesID: UUID?
  /// The Note's Mode; nil while an auto Recording's Mode is not known.
  public var mode: Mode?
  public var event: CalendarContext?
  /// The Note's title, one-liner, Item texts and transcript; empty before it
  /// is written.
  public var texts: [String]

  public init(seriesID: UUID?, mode: Mode?, event: CalendarContext?, texts: [String]) {
    self.seriesID = seriesID
    self.mode = mode
    self.event = event
    self.texts = texts
  }

  public init(_ note: Note) {
    self.init(
      seriesID: note.series?.id,
      mode: note.mode,
      event: note.calendarEvent,
      texts: [note.title, note.oneLiner] + (note.items ?? []).map(\.text)
        + note.segments.map(\.text))
  }
}

extension Array where Element == Rule {
  /// Replaces the Rule with the edited one's `id`, keeping its place in the
  /// list. A Rule that is no longer in the list is not added back.
  public mutating func update(_ edited: Rule) {
    guard let index = firstIndex(where: { $0.id == edited.id }) else { return }
    self[index] = edited
  }
}

extension Array where Element == String {
  /// Whether any of these texts holds `word` whole, in any case and without
  /// regard to accents.
  fileprivate func containsWhole(_ word: String) -> Bool {
    guard
      let expression = NSRegularExpression.wholeWord(
        word.trimmingCharacters(in: .whitespacesAndNewlines).folded)
    else { return false }
    return contains { expression.matches(in: $0.folded) }
  }
}
