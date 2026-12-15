import Foundation

/// Which Template the Wearer picked for one upcoming calendar event, on the
/// next-event card. It applies to the Recording that overlaps that event.
public struct TemplateChoice: Codable, Hashable, Sendable {
  public var template: TemplateID
  /// The event as the calendar gives it: its title and when it starts.
  public var eventTitle: String
  public var eventStart: Date

  public init(template: TemplateID, eventTitle: String, eventStart: Date) {
    self.template = template
    self.eventTitle = eventTitle
    self.eventStart = eventStart
  }
}

/// The Wearer's Templates and where they apply, apart from Rules and Series:
/// their own Templates, a default per Mode, and choices for upcoming events.
/// Kept on this device in UserDefaults next to the Rules (ADR-0005,
/// ADR-0012).
public struct TemplateSettings: Codable, Hashable, Sendable {
  /// The Templates the Wearer wrote, in the order they made them.
  public var custom: [Template]
  /// The Template each Mode is written with when nothing closer applies.
  public var modeDefaults: [Mode: TemplateID]
  /// Templates picked for upcoming events.
  public var eventChoices: [TemplateChoice]

  public static let defaultsKey = "templates"
  /// How long after its start an event's choice is kept.
  public static let eventChoiceLifetime: TimeInterval = 7 * 24 * 60 * 60

  public init(
    custom: [Template] = [], modeDefaults: [Mode: TemplateID] = [:],
    eventChoices: [TemplateChoice] = []
  ) {
    self.custom = custom
    self.modeDefaults = modeDefaults
    self.eventChoices = eventChoices
  }

  /// The Template with `id`, built-in in `language` or one of the Wearer's;
  /// nil for an ID that names neither, such as a deleted Template.
  public func template(_ id: TemplateID, in language: TemplateLanguage) -> Template? {
    id.isBuiltIn
      ? Template.builtIn(id, in: language) : custom.first { $0.id == id }
  }

  /// Every Template the Wearer can pick: the built-ins in `language`, then
  /// their own.
  public func all(in language: TemplateLanguage) -> [Template] {
    Template.builtIns(in: language) + custom
  }

  /// Adds a Template the Wearer wrote, or replaces the one with its ID,
  /// keeping its place. Built-ins cannot be replaced: duplicate one instead.
  public mutating func save(_ template: Template) {
    guard !template.isBuiltIn else { return }
    let template = template.limited()
    if let index = custom.firstIndex(where: { $0.id == template.id }) {
      custom[index] = template
    } else {
      custom.append(template)
    }
  }

  /// Removes one of the Wearer's Templates, and every Mode default and event
  /// choice that named it. Notes written with it keep their snapshot; Rules
  /// and Series that name it skip it until the Wearer picks another.
  public mutating func delete(_ id: TemplateID) {
    custom.removeAll { $0.id == id }
    modeDefaults = modeDefaults.filter { $0.value != id }
    eventChoices.removeAll { $0.template == id }
  }

  /// Picks `template` for the event that starts at `start`, replacing any
  /// earlier choice for it, and forgets choices for events long past.
  public mutating func choose(
    _ template: TemplateID, forEventTitled title: String, startingAt start: Date, now: Date
  ) {
    eventChoices.removeAll {
      ($0.eventTitle == title && $0.eventStart == start)
        || $0.eventStart < now.addingTimeInterval(-Self.eventChoiceLifetime)
    }
    eventChoices.append(TemplateChoice(template: template, eventTitle: title, eventStart: start))
  }

  /// The Template picked for the event titled `title` that starts at
  /// `start`; nil when none was.
  public func choice(forEventTitled title: String, startingAt start: Date) -> TemplateID? {
    eventChoices.last { $0.eventTitle == title && $0.eventStart == start }?.template
  }

  /// The Wearer's settings, or empty ones before they make any.
  public static func stored(in defaults: UserDefaults = .standard) -> TemplateSettings {
    defaults.data(forKey: defaultsKey)
      .flatMap { try? JSONDecoder().decode(TemplateSettings.self, from: $0) }
      ?? TemplateSettings()
  }

  public func store(in defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey)
  }
}

/// What is known about a Note when its Template is chosen.
public struct TemplateContext: Hashable, Sendable {
  /// The Template chosen for this Note itself: on the next-event card, or
  /// kept from an earlier re-write.
  public var chosen: TemplateID?
  /// The default of the Note's Series, if it has one.
  public var seriesDefault: TemplateID?
  /// What the Wearer's Rules are tested against.
  public var subject: RuleSubject

  public init(chosen: TemplateID? = nil, seriesDefault: TemplateID? = nil, subject: RuleSubject) {
    self.chosen = chosen
    self.seriesDefault = seriesDefault
    self.subject = subject
  }
}

/// A Template and the precedence step that chose it.
public struct ResolvedTemplate: Hashable, Sendable {
  public var template: Template
  public var source: TemplateSource

  public init(template: Template, source: TemplateSource) {
    self.template = template
    self.source = source
  }

  /// What the Note keeps of it.
  public var applied: AppliedTemplate { AppliedTemplate(template, source: source) }
}

extension TemplateSettings {
  /// The Template a Note is written with, by precedence (ADR-0012): chosen
  /// for this Note, then its Series' default, then the first of `rules`, in
  /// the Wearer's order, whose condition matches and that picks a Template,
  /// then the default for its Mode, then Default. A step that names a
  /// Template that no longer exists is passed over.
  public func resolve(
    _ context: TemplateContext, rules: [Rule], in language: TemplateLanguage
  ) -> ResolvedTemplate {
    func found(_ id: TemplateID?, _ source: TemplateSource) -> ResolvedTemplate? {
      guard let id, let template = template(id, in: language) else { return nil }
      return ResolvedTemplate(template: template.limited(), source: source)
    }
    let ruleTemplates = rules.lazy.filter { $0.template != nil && $0.matches(context.subject) }
      .compactMap { found($0.template, .rule) }
    return found(context.chosen, .note)
      ?? found(context.seriesDefault, .series)
      ?? ruleTemplates.first
      ?? found(context.subject.mode.flatMap { modeDefaults[$0] }, .mode)
      ?? ResolvedTemplate(template: .default(in: language), source: .default)
  }
}

extension TemplateSettings {
  /// Whether the Template `applied` was written with has changed since, so
  /// a re-write would read differently. A built-in is compared in every
  /// language it is written in, so a change of Note language is not a change
  /// to the Template.
  public func isOutdated(_ applied: AppliedTemplate, in language: TemplateLanguage) -> Bool {
    guard let id = applied.id else { return false }
    guard id.isBuiltIn else { return applied.isOutdated(comparedWith: template(id, in: language)) }
    return TemplateLanguage.allCases.allSatisfy {
      applied.isOutdated(comparedWith: template(id, in: $0))
    }
  }
}
